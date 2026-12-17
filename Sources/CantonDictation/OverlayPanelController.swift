import AppKit
import Combine
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayPanelController {
    private let panel: NonActivatingPanel
    private let hostingView: NSHostingView<OverlayPillView>
    private var cancellable: AnyCancellable?

    init(appState: AppState) {
        let rootView = OverlayPillView(appState: appState)
        self.hostingView = NSHostingView(rootView: rootView)

        let initialRect = NSRect(x: 0, y: 0, width: 320, height: 58)
        let panel = NonActivatingPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false
        panel.contentView = hostingView

        self.panel = panel

        cancellable = appState.$phase
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in
                self?.updateVisibility(for: phase)
            }
    }

    private func updateVisibility(for phase: DictationPhase) {
        if phase == .idle {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.panel.alphaValue == 0 {
                        self.panel.orderOut(nil)
                    }
                }
            }
            return
        }

        repositionOnActiveScreen()
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }
    }

    private func repositionOnActiveScreen() {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else { return }
        let visibleFrame = screen.visibleFrame

        // Let SwiftUI compute ideal fitting size
        let fittingSize = hostingView.fittingSize
        let width = max(190, min(fittingSize.width + 8, 440))
        let height = max(48, fittingSize.height)

        let originX = visibleFrame.midX - (width / 2)
        let originY = visibleFrame.minY + 26
        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
    }
}
