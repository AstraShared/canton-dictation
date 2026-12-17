import AppKit
import Combine
import SwiftUI

@main
struct CantonDictationApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let appState = AppState()
    private let mainWindowUIState = MainWindowUIState()
    private var overlayController: OverlayPanelController?
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var iconCancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep a Dock icon when main window is open; run cleanly as accessory when closed
        NSApp.setActivationPolicy(.regular)

        setupStatusItem()
        overlayController = OverlayPanelController(appState: appState)
        appState.startServices()

        // Show the main dashboard on launch so the user can check permissions & status immediately
        openMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindow()
        }
        return true
    }

    // MARK: - Menu Bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "Canton Dictation")
            button.image?.isTemplate = true
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: MenuBarView(
                appState: appState,
                onOpenMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openMainWindow()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        self.popover = popover

        iconCancellable = Publishers.CombineLatest(appState.$engineState, appState.$phase)
            .receive(on: RunLoop.main)
            .sink { [weak self] engineState, phase in
                self?.updateMenuBarIcon(engineState: engineState, phase: phase)
            }
    }

    private func updateMenuBarIcon(engineState: EngineState, phase: DictationPhase) {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        if phase.isListening {
            symbolName = "waveform.circle.fill"
        } else if phase == .transcribing {
            symbolName = "ellipsis.circle.fill"
        } else {
            switch engineState {
            case .ready:
                symbolName = "waveform.circle"
            case .starting, .loadingModel:
                symbolName = "arrow.down.circle"
            case .error:
                symbolName = "exclamationmark.circle"
            }
        }
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Canton Dictation")
        img?.isTemplate = true
        button.image = img
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            appState.permissions.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Main Window

    func openMainWindow() {
        NSApp.setActivationPolicy(.regular)

        if let existing = mainWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = MainWindowView(appState: appState, uiState: mainWindowUIState)
        let hostingController = NSHostingController(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Canton Dictation"
        window.contentViewController = hostingController
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self

        mainWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Stay quietly running in the menu bar when the dashboard window is closed
        NSApp.setActivationPolicy(.accessory)
    }
}
