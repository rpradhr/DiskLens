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
        if panel == nil {
            let content = QuickFindView(state: state) { [weak self] in
                self?.panel?.orderOut(nil)
            }
            .frame(width: 780, height: 480)
            .background(.ultraThinMaterial)

            let hosting = NSHostingController(rootView: content)
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 480),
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
