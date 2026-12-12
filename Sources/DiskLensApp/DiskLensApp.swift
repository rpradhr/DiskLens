import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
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
                .preferredColorScheme(appState.theme.defaultColorScheme)
                .onAppear {
                    NSApp.appearance = appState.theme.nsAppearance
                }
                .onChange(of: appState.theme) { _, newTheme in
                    NSApp.appearance = newTheme.nsAppearance
                }
                .task {
                    GlobalHotKeyManager.shared.registerOptionSpace {
                        QuickFindPanelController.shared.toggle(state: appState)
                    }
                }
        }
        .defaultSize(width: 1260, height: 820)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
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

                Button("Find / Filter") {
                    appState.focusSearch()
                }
                .keyboardShortcut("f", modifiers: .command)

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
                ForEach(ThemeFamily.allCases) { family in
                    Section(family.rawValue) {
                        ForEach(AppTheme.allCases.filter { $0.family == family }) { theme in
                            Button {
                                appState.theme = theme
                                Haptics.tap()
                            } label: {
                                if appState.theme == theme {
                                    Label(theme.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(theme.rawValue)
                                }
                            }
                        }
                    }
                }
            }
        }

        MenuBarExtra {
            if let vol = appState.volumeInfo {
                Text("Macintosh HD: \(AppState.formatBytes(vol.volumeAvailableBytes)) free")
                if vol.purgeableBytes > 0 {
                    Text("Purgeable: \(AppState.formatBytes(vol.purgeableBytes))")
                }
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

            Menu("Jump to View") {
                ForEach(SidebarSection.allCases) { section in
                    Button(section.rawValue) {
                        appState.activeSection = section
                        openWindow(id: "main")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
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
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: Self.strataMenuBarIcon())
                if let vol = appState.volumeInfo {
                    Text(AppState.formatBytes(vol.volumeAvailableBytes))
                        .monospacedDigit()
                }
            }
        }
    }

    private static func strataMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            // Top platter (solid with spindle cutout feel)
            let top = NSBezierPath(ovalIn: NSRect(x: 2.5, y: 10.5, width: 13, height: 5))
            top.lineWidth = 1.4
            top.stroke()

            let spindle = NSBezierPath(ovalIn: NSRect(x: 7.0, y: 12.1, width: 4, height: 1.8))
            spindle.fill()

            // Middle platter
            let mid = NSBezierPath(ovalIn: NSRect(x: 2.5, y: 6.5, width: 13, height: 5))
            mid.lineWidth = 1.3
            mid.stroke()

            // Bottom platter
            let bot = NSBezierPath(ovalIn: NSRect(x: 2.5, y: 2.5, width: 13, height: 5))
            bot.lineWidth = 1.3
            bot.stroke()

            return true
        }
        image.isTemplate = true
        return image
    }
}
