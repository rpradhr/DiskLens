import SwiftUI
import DiskLensCore

struct ContentView: View {
    @Bindable var state: AppState
    @FocusState private var isFilterFocused: Bool
    @State private var isThemeStudioPresented: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            // Left Expressive Floating Icon Rail
            ExpressiveIconRail(state: state, isThemeStudioPresented: $isThemeStudioPresented)

            // Main Expressive Canvas
            VStack(spacing: 0) {
                // Single Unified Top Header Bar
                ExpressiveTopBar(
                    state: state,
                    isFilterFocused: $isFilterFocused,
                    isThemeStudioPresented: $isThemeStudioPresented
                )

                // Dismissible status / error banners
                if let err = state.errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.callout)
                        Spacer()
                        Button("Dismiss") { state.errorMessage = nil }
                            .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }

                if let status = state.statusMessage {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(state.theme.reclaimColor)
                        Text(status)
                            .font(.callout)
                        Spacer()
                        Button("Dismiss") { state.statusMessage = nil }
                            .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(state.theme.reclaimColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }

                // Active Section Content inside clean rounded stage
                Group {
                    switch state.activeSection {
                    case .overview:
                        PulseView(state: state)
                    case .spaceMap:
                        SpaceMapView(state: state)
                    case .quickFind:
                        QuickFindView(state: state)
                    case .duplicates:
                        DuplicatesView(state: state)
                    case .categories:
                        SmartCategoriesView(state: state)
                    case .growthDiff:
                        GrowthDiffView(state: state)
                    case .appsOrphans:
                        AppsOrphansView(state: state)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.trailing, 14)
                .padding(.bottom, 14)
            }
            .overlay {
                SparkleBurstOverlay(trigger: state.celebrationTrigger, palette: state.theme.chartPalette)
            }
        }
        .background(state.theme.surfaceTint.opacity(0.65))
        .sheet(isPresented: $state.isCollectorPresented) {
            CollectorSheetView(state: state)
        }
        .task {
            if state.connectedDrives.isEmpty {
                await state.loadConnectedDrives()
            }
            if state.scanResult == nil {
                await state.runScan()
            }
        }
        .onChange(of: state.activeSection) { _, section in
            if section == .growthDiff {
                Task { await state.loadDiff() }
            } else if section == .appsOrphans {
                Task { await state.loadAppsAndOrphans() }
            }
        }
        .onChange(of: state.filterFocusNonce) { _, _ in
            isFilterFocused = true
        }
    }
}

// MARK: - Left Expressive Icon Rail

private struct ExpressiveIconRail: View {
    @Bindable var state: AppState
    @Binding var isThemeStudioPresented: Bool

    var body: some View {
        VStack(spacing: 8) {
            // Room for hiddenTitleBar traffic lights
            Spacer().frame(height: 30)

            StrataDiscIcon(theme: state.theme, isActive: state.isScanning || state.isIndexingSemantic)
                .frame(width: 30, height: 30)
                .padding(.bottom, 6)
                .help("DiskLens")

            ForEach(SidebarSection.allCases) { section in
                let isSelected = state.activeSection == section
                Button {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        state.activeSection = section
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 3) {
                            Image(systemName: section.symbol)
                                .font(.system(size: 16, weight: .semibold))
                            Text(section.shortLabel)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .frame(width: 56, height: 48)
                        .foregroundStyle(isSelected ? state.theme.accentColor : .secondary)
                        .background(
                            isSelected ? state.theme.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )

                        if section == .categories, let count = state.scanResult?.categoryMatches.count, count > 0 {
                            RailBadge(count: count, color: state.theme.reclaimColor)
                        } else if section == .duplicates, let count = state.duplicateReport?.groupCount, count > 0 {
                            RailBadge(count: count, color: state.theme.growthColor)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(section.rawValue)
            }

            Spacer()

            if let vol = state.volumeInfo {
                VStack(spacing: 2) {
                    Text(AppState.formatBytes(vol.volumeAvailableBytes))
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("free")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            Button {
                state.chooseFolder()
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 40, height: 36)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .help("Choose folder to scan (⌘O)")

            Button {
                isThemeStudioPresented.toggle()
            } label: {
                Image(systemName: "paintpalette")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(state.theme.accentColor)
                    .frame(width: 40, height: 36)
                    .background(state.theme.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isThemeStudioPresented, arrowEdge: .trailing) {
                ThemeStudioPopover(state: state)
            }
            .help("Theme Studio")
            .padding(.bottom, 14)
        }
        .frame(width: 78)
    }
}

private struct RailBadge: View {
    let count: Int
    let color: Color

    var body: some View {
        Text("\(min(count, 99))")
            .font(.system(size: 9, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(color, in: Capsule())
            .offset(x: -2, y: 2)
    }
}

// MARK: - Single Unified Top Header Bar

private struct ExpressiveTopBar: View {
    @Bindable var state: AppState
    var isFilterFocused: FocusState<Bool>.Binding
    @Binding var isThemeStudioPresented: Bool
    @State private var isSearchHovered: Bool = false

    private var folderDisplayName: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if state.scanPath == home { return "~" }
        return URL(fileURLWithPath: state.scanPath).lastPathComponent
    }

    private var placeholder: String {
        switch state.activeSection {
        case .overview: return "Search files, OCR screenshots, PDFs, or filter DiskLens…"
        case .spaceMap: return "Search scanned files & folders, or press ↵ for Quick Find…"
        case .duplicates: return "Filter duplicate groups by filename or path…"
        case .categories: return "Filter caches & rules by name or path…"
        case .growthDiff: return "Filter growth entries by path…"
        case .appsOrphans: return "Filter installed apps & orphans…"
        case .quickFind: return "Search files…"
        }
    }

    var body: some View {
        let isFocused = isFilterFocused.wrappedValue
        let isElevated = isFocused || isSearchHovered

        HStack(spacing: 12) {
            // Compact Folder Pill + Rescan
            HStack(spacing: 6) {
                Button {
                    state.chooseFolder()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .font(.caption)
                            .foregroundStyle(state.theme.accentColor)
                        Text(folderDisplayName)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Scanning \(state.scanPath) — click to change (⌘O)")

                Button {
                    Task { await state.runScan() }
                } label: {
                    if state.isScanning {
                        ProgressView().controlSize(.small)
                            .frame(width: 28, height: 28)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .background(Color(nsColor: .controlBackgroundColor), in: Circle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(state.isScanning)
                .help("Rescan folder (⌘R)")
            }

            Spacer(minLength: 0)

            // Centered Google-Style Capsule Search Pill
            if state.activeSection != .quickFind {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isFocused ? state.theme.accentColor : .secondary)

                    TextField(placeholder, text: $state.filterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14.5))
                        .focused(isFilterFocused)
                        .onSubmit {
                            if !state.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                state.pivotToQuickFind()
                            }
                        }

                    if !state.filterQuery.isEmpty {
                        Button {
                            state.filterQuery = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Divider().frame(height: 16)

                        Button {
                            state.pivotToQuickFind()
                        } label: {
                            Label("Search Mac", systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(state.theme.accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(state.theme.accentColor)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("⌘F")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.10), in: Capsule())

                        Divider().frame(height: 16)

                        Button {
                            QuickFindPanelController.shared.toggle(state: state)
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(state.theme.accentColor)
                        }
                        .buttonStyle(.plain)
                        .help("Floating Quick Find (⌥Space)")
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 42)
                .frame(maxWidth: 560)
                .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(
                            isFocused
                                ? state.theme.accentColor.opacity(0.75)
                                : Color.primary.opacity(isSearchHovered ? 0.18 : 0.10),
                            lineWidth: isFocused ? 1.4 : 1.0
                        )
                )
                .shadow(
                    color: Color.black.opacity(isElevated ? 0.12 : 0.05),
                    radius: isElevated ? 10 : 4,
                    x: 0,
                    y: isElevated ? 3 : 1.5
                )
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.15)) {
                        isSearchHovered = hovering
                    }
                }
            }

            Spacer(minLength: 0)

            // Accounting Mode + Dynamic-Island Collector Pill
            HStack(spacing: 8) {
                Picker("Accounting", selection: $state.sizeMode) {
                    ForEach(SizeMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 144)

                Button {
                    state.isCollectorPresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.semibold))
                        Text(state.stagedActions.isEmpty
                             ? "Collector"
                             : "Reclaim \(AppState.formatBytes(state.totalStagedBytes)) (\(state.stagedActions.count))")
                            .font(.callout.weight(.semibold))
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        state.stagedActions.isEmpty ? Color(nsColor: .controlBackgroundColor) : state.theme.accentColor,
                        in: Capsule()
                    )
                    .foregroundStyle(state.stagedActions.isEmpty ? Color.primary : Color.white)
                }
                .buttonStyle(.plain)
                .help("Open Collector Basket (⌘K)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

private struct StrataDiscIcon: View {
    let theme: AppTheme
    let isActive: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 0.094, green: 0.094, blue: 0.106))
            VStack(spacing: isActive && pulse ? -1.4 : -2.8) {
                ZStack {
                    Ellipse()
                        .fill(Color(red: 0.973, green: 0.980, blue: 0.988).opacity(0.92))
                        .overlay(Ellipse().stroke(Color.white, lineWidth: 0.8))
                        .frame(width: 17, height: 6.5)
                    Ellipse()
                        .fill(Color(red: 0.094, green: 0.094, blue: 0.106))
                        .frame(width: 5, height: 1.9)
                }
                Ellipse()
                    .fill(theme.reclaimColor.opacity(0.36))
                    .overlay(Ellipse().stroke(theme.reclaimColor, lineWidth: 1.0))
                    .frame(width: 17, height: 6.5)
                Ellipse()
                    .fill(theme.accentColor.opacity(0.32))
                    .overlay(Ellipse().stroke(theme.accentColor, lineWidth: 1.0))
                    .frame(width: 17, height: 6.5)
            }
            .animation(isActive ? .easeInOut(duration: 0.85).repeatForever(autoreverses: true) : .default, value: pulse)
        }
        .onAppear {
            pulse = isActive
        }
        .onChange(of: isActive) { _, active in
            pulse = active
        }
    }
}
