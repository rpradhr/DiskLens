import SwiftUI
import DiskLensCore

struct ContentView: View {
    @Bindable var state: AppState
    @FocusState private var isFilterFocused: Bool
    @State private var isThemeStudioPresented: Bool = false

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $state.activeSection) { section in
                NavigationLink(value: section) {
                    HStack {
                        Label(section.rawValue, systemImage: section.symbol)
                        Spacer()
                        if section == .categories, let count = state.scanResult?.categoryMatches.count, count > 0 {
                            Text("\(count)")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.secondary.opacity(0.16), in: Capsule())
                        } else if section == .duplicates, let count = state.duplicateReport?.groupCount, count > 0 {
                            Text("\(count)")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.18), in: Capsule())
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top) {
                HStack(spacing: 9) {
                    StrataDiscIcon(theme: state.theme, isActive: state.isScanning || state.isIndexingSemantic)
                        .frame(width: 24, height: 24)
                    Text("DiskLens")
                        .font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
            .safeAreaInset(edge: .bottom) {
                if let vol = state.volumeInfo {
                    VStack(alignment: .leading, spacing: 6) {
                        Divider()
                        Text("Macintosh HD")
                            .font(.caption.weight(.semibold))
                        ProgressView(
                            value: Double(max(0, vol.volumeUsedBytes)),
                            total: Double(max(1, vol.volumeTotalBytes))
                        )
                        .tint(vol.volumeAvailableBytes < 50_000_000_000 ? .orange : .accentColor)
                        HStack {
                            Text("\(AppState.formatBytes(vol.volumeAvailableBytes)) free")
                                .contentTransition(.numericText())
                            Spacer()
                            if vol.purgeableBytes > 0 {
                                Text("\(AppState.formatBytes(vol.purgeableBytes)) purgeable")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption2.monospacedDigit())
                    }
                    .padding(12)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            VStack(spacing: 0) {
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
                    .background(Color.red.opacity(0.1))
                }

                if let status = state.statusMessage {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(status)
                            .font(.callout)
                        Spacer()
                        Button("Dismiss") { state.statusMessage = nil }
                            .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.green.opacity(0.1))
                }

                if let summary = state.scanResult?.summary, let hidden = state.scanResult?.hiddenSpace {
                    HiddenSpaceStrip(summary: summary, hidden: hidden, state: state)
                    Divider()
                }

                if let insight = state.topInsight {
                    StorageInsightBanner(insight: insight, state: state)
                    Divider()
                }

                if state.activeSection != .quickFind {
                    InAppSearchBar(state: state, isFilterFocused: $isFilterFocused)
                    Divider()
                }

                Group {
                    switch state.activeSection {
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
            }
            .overlay {
                SparkleBurstOverlay(trigger: state.celebrationTrigger, palette: state.theme.chartPalette)
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button {
                        state.chooseFolder()
                    } label: {
                        Label("Choose Folder", systemImage: "folder")
                    }
                    .help("Choose folder to scan (⌘O)")

                    TextField("Path", text: $state.scanPath)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220, idealWidth: 300)
                        .onSubmit {
                            Task { await state.runScan() }
                        }

                    Button {
                        Task { await state.runScan() }
                    } label: {
                        if state.isScanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Scan", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(state.isScanning)
                    .help("Scan folder (⌘R)")
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        QuickFindPanelController.shared.toggle(state: state)
                    } label: {
                        Label("Quick Find", systemImage: "magnifyingglass")
                    }
                    .help("Floating Quick Find (⌥Space or ⌘⇧F)")

                    Button {
                        isThemeStudioPresented.toggle()
                    } label: {
                        Label("Theme", systemImage: "paintpalette")
                    }
                    .popover(isPresented: $isThemeStudioPresented, arrowEdge: .bottom) {
                        ThemeStudioPopover(state: state)
                    }
                    .help("Open Theme Studio (2026 Apple, Google & Studio Themes)")

                    Picker("Accounting", selection: $state.sizeMode) {
                        ForEach(SizeMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)

                    Button {
                        state.isCollectorPresented = true
                    } label: {
                        Label(
                            "Collector (\(state.stagedActions.count)) · \(AppState.formatBytes(state.totalStagedBytes))",
                            systemImage: "trash"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Open Collector Basket (⌘K)")
                }
            }
        }
        .sheet(isPresented: $state.isCollectorPresented) {
            CollectorSheetView(state: state)
        }
        .task {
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

private struct InAppSearchBar: View {
    @Bindable var state: AppState
    var isFilterFocused: FocusState<Bool>.Binding
    @State private var isHovered: Bool = false

    private var placeholder: String {
        switch state.activeSection {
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
        let isElevated = isFocused || isHovered

        HStack {
            Spacer(minLength: 0)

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
                    .help("Clear search")

                    Divider()
                        .frame(height: 16)

                    Button {
                        state.pivotToQuickFind()
                    } label: {
                        Label("Search Mac", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(state.theme.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(state.theme.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Search across your entire Mac with Quick Find (OCR + PDF + Semantic)")
                } else {
                    Text("⌘F")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.10), in: Capsule())

                    Divider()
                        .frame(height: 16)

                    Button {
                        state.pivotToQuickFind()
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(state.theme.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Open Quick Find across your whole Mac (⌥Space)")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .frame(maxWidth: 680)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        isFocused
                            ? state.theme.accentColor.opacity(0.75)
                            : Color.primary.opacity(isHovered ? 0.18 : 0.10),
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
                    isHovered = hovering
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(state.theme.surfaceTint)
    }
}

private struct HiddenSpaceStrip: View {
    let summary: ScanSummary
    let hidden: HiddenSpaceInfo
    let state: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                MetricPill(title: "Physical", value: AppState.formatBytes(summary.totalPhysicalBytes))
                MetricPill(title: "Logical", value: AppState.formatBytes(summary.totalLogicalBytes))
                MetricPill(title: "APFS Clones Saved", value: AppState.formatBytes(summary.cloneSavingsBytes))
                MetricPill(title: "Hard Links Deduped", value: AppState.formatBytes(summary.hardLinkDedupeBytes))
                MetricPill(title: "Files", value: "\(summary.fileCount.formatted())")
                MetricPill(title: "Scan Time", value: "\(summary.durationMs) ms")
                if !hidden.localSnapshots.isEmpty {
                    Button("Purge \(hidden.localSnapshots.count) Snapshot(s)") {
                        for snap in hidden.localSnapshots {
                            state.stage(CollectorAction(
                                kind: .purgeSnapshot,
                                path: snap.dateString,
                                label: "Time Machine Snapshot \(snap.dateString)",
                                estimatedBytes: hidden.purgeableBytes,
                                safetyTier: .safeToPurge
                            ))
                        }
                        state.isCollectorPresented = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }
}

private struct MetricPill: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
    }
}

private struct StrataDiscIcon: View {
    let theme: AppTheme
    let isActive: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(red: 0.094, green: 0.094, blue: 0.106))
            VStack(spacing: isActive && pulse ? -1.4 : -2.5) {
                ZStack {
                    Ellipse()
                        .fill(Color(red: 0.973, green: 0.980, blue: 0.988).opacity(0.92))
                        .overlay(Ellipse().stroke(Color.white, lineWidth: 0.8))
                        .frame(width: 14, height: 5.5)
                    Ellipse()
                        .fill(Color(red: 0.094, green: 0.094, blue: 0.106))
                        .frame(width: 4.2, height: 1.6)
                }
                Ellipse()
                    .fill(theme.reclaimColor.opacity(0.36))
                    .overlay(Ellipse().stroke(theme.reclaimColor, lineWidth: 0.9))
                    .frame(width: 14, height: 5.5)
                Ellipse()
                    .fill(theme.accentColor.opacity(0.32))
                    .overlay(Ellipse().stroke(theme.accentColor, lineWidth: 0.9))
                    .frame(width: 14, height: 5.5)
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
