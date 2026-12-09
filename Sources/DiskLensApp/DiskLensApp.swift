import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { @MainActor in
            GlobalHotKeyManager.shared.unregister()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct DiskLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("DiskLens", id: "main") {
            ContentView(state: appState)
                .frame(minWidth: 1020, minHeight: 680)
                .tint(appState.theme.accentColor)
                .task {
                    GlobalHotKeyManager.shared.registerOptionSpace {
                        QuickFindPanelController.shared.toggle(state: appState)
                    }
                }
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

                Button("Floating Quick Find (⌥Space)") {
                    QuickFindPanelController.shared.toggle(state: appState)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Index Docs & Desktop (PDF + OCR + Semantic)") {
                    Task { await appState.indexDefaultFolders() }
                }

                Divider()

                Button("Open Collector Basket") {
                    appState.isCollectorPresented = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }

            CommandMenu("Theme") {
                Picker("Color Theme", selection: $appState.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.rawValue).tag(theme)
                    }
                }
            }
        }

        MenuBarExtra("DiskLens", systemImage: "opticaldiscdrive.fill") {
            if let vol = appState.volumeInfo {
                Text("Macintosh HD: \(AppState.formatBytes(vol.volumeAvailableBytes)) free")
            }
            Text("Semantic Index: \(appState.semanticStats.indexedFileCount) doc(s)")

            Divider()

            Button("Quick Find (⌥Space)") {
                QuickFindPanelController.shared.toggle(state: appState)
            }

            Button("Open DiskLens Window") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }

            Button(appState.isIndexingSemantic ? "Indexing Documents & Desktop…" : "Index Docs & Desktop") {
                Task { await appState.indexDefaultFolders() }
            }
            .disabled(appState.isIndexingSemantic)

            Divider()

            Button("Quit DiskLens") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
