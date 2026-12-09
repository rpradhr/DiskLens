import AppKit
import SwiftUI

@MainActor
final class QuickFindPanelController {
    static let shared = QuickFindPanelController()

    private var panel: NSPanel?

    func toggle(state: AppState) {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
            return
        }
        show(state: state)
    }

    func show(state: AppState) {
        state.quickFindFocusNonce += 1
        if panel == nil {
            let content = QuickFindView(state: state) { [weak self] in
                self?.panel?.orderOut(nil)
            }
            .frame(width: 840, height: 540)
            .background(.ultraThinMaterial)
            .preferredColorScheme(state.appearance.colorScheme)

            let hosting = NSHostingController(rootView: content)
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 840, height: 540),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isMovableByWindowBackground = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentViewController = hosting
            p.center()
            panel = p
        }

        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
