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
        let content = QuickFindView(state: state) { [weak self] in
            self?.panel?.orderOut(nil)
        }
        .frame(width: 840, height: 540)
        .background(state.theme.canvasBackground)
        .preferredColorScheme(state.theme.defaultColorScheme)

        if panel == nil {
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
        } else if let hosting = panel?.contentViewController as? NSHostingController<AnyView> {
            hosting.rootView = AnyView(content)
        } else {
            panel?.contentViewController = NSHostingController(rootView: content)
        }

        panel?.appearance = state.theme.nsAppearance
        panel?.backgroundColor = state.theme.nsCanvasColor
        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
