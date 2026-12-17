import AppKit
import ApplicationServices
import Carbon
import Foundation

@MainActor
final class HotkeyManager {
    var option: HotkeyOption = .rightOption {
        didSet {
            resetState()
        }
    }

    var onStartListening: ((_ handsFree: Bool) -> Void)?
    var onStopListening: (() -> Void)?
    var onCancelListening: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?

    // Gesture state machine (Hold-to-Talk + Double-Tap Hands-Free)
    private var isTriggerDown = false
    private var isHandsFreeActive = false
    private var isHoldActive = false
    private var pressStartTime: TimeInterval = 0
    private var lastQuickTapTime: TimeInterval = 0

    // Keycodes on macOS
    private let kRightOptionKeyCode: UInt16 = 61
    private let kRightCommandKeyCode: UInt16 = 54
    private let kFnKeyCode: UInt16 = 63
    private let kSpaceKeyCode: UInt16 = 49
    private let kEscapeKeyCode: UInt16 = 53

    func start() {
        stop()
        installMonitors()
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        for monitor in [globalFlagsMonitor, localFlagsMonitor, globalKeyMonitor, localKeyMonitor] {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
        globalFlagsMonitor = nil
        localFlagsMonitor = nil
        globalKeyMonitor = nil
        localKeyMonitor = nil
        resetState()
    }

    func externalDidStop() {
        isHandsFreeActive = false
        isHoldActive = false
        isTriggerDown = false
    }

    private func resetState() {
        isTriggerDown = false
        isHandsFreeActive = false
        isHoldActive = false
        pressStartTime = 0
        lastQuickTapTime = 0
    }

    private func installMonitors() {
        // 1. Prefer CGEventTap when Accessibility permission is granted (can swallow Option+Space cleanly)
        if AXIsProcessTrusted() {
            let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
            let userInfo = Unmanaged.passUnretained(self).toOpaque()

            if let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: { _, type, event, refcon in
                    guard let refcon else { return Unmanaged.passUnretained(event) }
                    let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()

                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let tap = manager.eventTap {
                            CGEvent.tapEnable(tap: tap, enable: true)
                        }
                        return Unmanaged.passUnretained(event)
                    }

                    let consumed = MainActor.assumeIsolated {
                        manager.handleCGEvent(type: type, event: event)
                    }
                    return consumed ? nil : Unmanaged.passUnretained(event)
                },
                userInfo: userInfo
            ) {
                eventTap = tap
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
                runLoopSource = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                return
            }
        }

        // 2. Fallback to NSEvent global + local monitors (works even before Accessibility is enabled)
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleModifierChange(keyCode: event.keyCode, flags: event.modifierFlags)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleModifierChange(keyCode: event.keyCode, flags: event.modifierFlags)
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                _ = self?.handleKeyDown(keyCode: event.keyCode, flags: event.modifierFlags, isRepeat: event.isARepeat)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = self?.handleKeyDown(keyCode: event.keyCode, flags: event.modifierFlags, isRepeat: event.isARepeat) ?? false
            return consumed ? nil : event
        }
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if type == .flagsChanged {
            handleModifierChange(keyCode: keyCode, flags: flags)
            return false
        } else if type == .keyDown {
            return handleKeyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
        }
        return false
    }

    private func handleKeyDown(keyCode: UInt16, flags: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        // Escape cancels active recording cleanly
        if keyCode == kEscapeKeyCode && (isHoldActive || isHandsFreeActive) {
            isHoldActive = false
            isHandsFreeActive = false
            isTriggerDown = false
            onCancelListening?()
            return true
        }

        // Option + Space toggle mode
        if option == .optionSpace && !isRepeat && keyCode == kSpaceKeyCode {
            let cleanFlags = flags.intersection([.option, .command, .control, .shift])
            if cleanFlags == .option {
                if isHandsFreeActive {
                    isHandsFreeActive = false
                    onStopListening?()
                } else {
                    isHandsFreeActive = true
                    onStartListening?(true)
                }
                return true
            }
        }

        return false
    }

    private func handleModifierChange(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        guard option.isHoldModifier else { return }

        let targetKeyCode: UInt16
        let requiredFlag: NSEvent.ModifierFlags
        switch option {
        case .rightOption:
            targetKeyCode = kRightOptionKeyCode
            requiredFlag = .option
        case .fnGlobe:
            targetKeyCode = kFnKeyCode
            requiredFlag = .function
        case .rightCommand:
            targetKeyCode = kRightCommandKeyCode
            requiredFlag = .command
        case .optionSpace:
            return
        }

        guard keyCode == targetKeyCode else { return }

        // Ignore chorded modifiers (e.g., Cmd+RightOption)
        let otherModifiers = flags.intersection([.command, .control, .option, .shift]).subtracting(requiredFlag)
        let pressed = flags.contains(requiredFlag) && otherModifiers.isEmpty

        let now = ProcessInfo.processInfo.systemUptime

        if pressed && !isTriggerDown {
            isTriggerDown = true
            pressStartTime = now

            // If hands-free recording is active, tapping the trigger stops it
            if isHandsFreeActive {
                isHandsFreeActive = false
                onStopListening?()
                return
            }

            // Double-tap within 380ms locks hands-free mode ON
            if now - lastQuickTapTime < 0.38 {
                lastQuickTapTime = 0
                isHandsFreeActive = true
                isHoldActive = false
                onStartListening?(true)
                return
            }

            // Otherwise begin Hold-to-Talk immediately
            isHoldActive = true
            onStartListening?(false)
        } else if !pressed && isTriggerDown {
            isTriggerDown = false
            let heldDuration = now - pressStartTime

            if isHandsFreeActive {
                // Keep recording in hands-free mode after release
                return
            }

            if isHoldActive {
                isHoldActive = false
                if heldDuration < 0.24 {
                    // Quick tap: cancel accidental bump and arm double-tap detection
                    lastQuickTapTime = now
                    onCancelListening?()
                } else {
                    onStopListening?()
                }
            }
        }
    }
}
