import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DiskLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("DiskLens") {
            ContentView(state: appState)
                .frame(minWidth: 1020, minHeight: 680)
        }
        .defaultSize(width: 1260, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") {
                    appState.chooseFolder()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Rescan Current Folder") {
                    Task { await appState.runScan() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Find Duplicates") {
                    appState.activeSection = .duplicates
                    Task { await appState.runDuplicateScan() }
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("Floating Quick Find") {
                    QuickFindPanelController.shared.toggle(state: appState)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Divider()

                Button("Open Collector Basket") {
                    appState.isCollectorPresented = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }
    }
}
