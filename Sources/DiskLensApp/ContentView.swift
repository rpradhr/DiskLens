import SwiftUI
import DiskLensCore

struct ContentView: View {
    @Bindable var state: AppState
    @FocusState private var isFilterFocused: Bool
    @State private var isThemeStudioPresented: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            // Left Calm 2-Column Sidebar (244pt)
            CalmSidebar(state: state, isThemeStudioPresented: $isThemeStudioPresented)

            // Main Canvas
            VStack(spacing: 0) {
                // Single Unified Top Header Bar
                ExpressiveTopBar(
                    state: state,
                    isFilterFocused: $isFilterFocused
                )

                Rectangle()
                    .fill(state.theme.borderColor)
                    .frame(height: 1)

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
                    .padding(.top, 10)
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
                    .padding(.top, 10)
                }

                // Active Section Content on seamless theme canvas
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
            }
            .background(state.theme.canvasBackground)
            .overlay {
                SparkleBurstOverlay(trigger: state.celebrationTrigger, palette: state.theme.chartPalette)
            }
        }
        .background(state.theme.canvasBackground)
        .background(WindowThemeBridge(theme: state.theme))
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

// MARK: - Calm 2-Column Sidebar

private struct CalmSidebar: View {
    @Bindable var state: AppState
    @Binding var isThemeStudioPresented: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Brand Row
                HStack(spacing: 10) {
                    StrataDiscIcon(theme: state.theme, isActive: state.isScanning || state.isIndexingSemantic)
                        .frame(width: 28, height: 28)

                    Text("DiskLens")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(-0.2)

                    Spacer()

                    Button {
                        isThemeStudioPresented.toggle()
                    } label: {
                        Image(systemName: "paintpalette")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(state.theme.accentColor)
                            .frame(width: 28, height: 28)
                            .background(state.theme.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $isThemeStudioPresented, arrowEdge: .trailing) {
                        ThemeStudioPopover(state: state)
                    }
                    .help("Theme Studio")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                // Connected Drives Section
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("CONNECTED DRIVES")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            Task { await state.loadConnectedDrives() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isLoadingDrives)
                        .help("Refresh Connected Drives")
                    }
                    .padding(.horizontal, 14)

                    if state.connectedDrives.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Detecting drives…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(state.theme.surfaceBackground.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 10)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(state.connectedDrives.prefix(4)) { drive in
                                let isSelected = state.selectedDriveMount == drive.mountPoint
                                SidebarDriveCard(drive: drive, isSelected: isSelected, theme: state.theme) {
                                    state.selectedDriveMount = drive.mountPoint
                                    state.scanDrive(drive)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                }

                // Workspace Navigation Section
                VStack(alignment: .leading, spacing: 4) {
                    Text("WORKSPACE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 2)

                    ForEach(SidebarSection.allCases) { section in
                        let isSelected = state.activeSection == section
                        Button {
                            Haptics.tap()
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                                state.activeSection = section
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: section.symbol)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(width: 18)

                                Text(section.rawValue)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)

                                Spacer()

                                if section == .categories, let count = state.scanResult?.categoryMatches.count, count > 0 {
                                    SidebarCountBadge(count: count, color: state.theme.reclaimColor)
                                } else if section == .duplicates, let count = state.duplicateReport?.groupCount, count > 0 {
                                    SidebarCountBadge(count: count, color: state.theme.growthColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .foregroundStyle(isSelected ? state.theme.accentColor : .primary.opacity(0.82))
                            .background(
                                isSelected ? state.theme.accentColor.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                    }
                }

                Spacer(minLength: 8)

                // Bottom Footer Bar
                VStack(spacing: 8) {
                    Button {
                        state.chooseFolder()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .font(.caption.weight(.semibold))
                            Text("Choose Folder…")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("⌘O")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(state.theme.borderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        isThemeStudioPresented.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle().fill(state.theme.canvasBackground)
                                Circle().trim(from: 0, to: 0.5).fill(state.theme.accentColor)
                            }
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(state.theme.borderColor, lineWidth: 1))

                            Text(state.theme.shortName)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)

                            Spacer()

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(state.theme.borderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
            }
            .frame(width: 243)
            .background(state.theme.sidebarBackground)

            Rectangle()
                .fill(state.theme.borderColor)
                .frame(width: 1)
        }
        .frame(width: 244)
    }
}

private struct SidebarDriveCard: View {
    let drive: ConnectedDriveInfo
    let isSelected: Bool
    let theme: AppTheme
    let onSelect: () -> Void

    private var healthColor: Color {
        switch drive.healthStatus {
        case .healthy: return theme.reclaimColor
        case .warning: return theme.growthColor
        case .critical: return .red
        }
    }

    var body: some View {
        let total = Double(max(Int64(1), drive.totalBytes))
        let usedRatio = min(1.0, max(0.0, Double(drive.usedBytes) / total))

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: drive.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? theme.accentColor : .secondary)

                    Text(drive.volumeName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text("\(drive.healthScore)/100")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(healthColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(healthColor)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(theme.accentColor)
                            .frame(width: geo.size.width * usedRatio)
                    }
                }
                .frame(height: 4)

                HStack {
                    Text("\(AppState.formatBytes(drive.availableBytes)) free")
                    Spacer()
                    Text(AppState.formatBytes(drive.totalBytes))
                }
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(
                isSelected ? theme.surfaceBackground : theme.surfaceBackground.opacity(0.45),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? theme.accentColor.opacity(0.55) : theme.borderColor, lineWidth: isSelected ? 1.2 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct SidebarCountBadge: View {
    let count: Int
    let color: Color

    var body: some View {
        Text("\(min(count, 99))")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.15), in: Capsule())
    }
}

// MARK: - Single Unified Top Header Bar

private struct ExpressiveTopBar: View {
    @Bindable var state: AppState
    var isFilterFocused: FocusState<Bool>.Binding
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
                    .background(state.theme.surfaceBackground, in: Capsule())
                    .overlay(Capsule().stroke(state.theme.borderColor, lineWidth: 1))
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
                            .background(state.theme.surfaceBackground, in: Circle())
                            .overlay(Circle().stroke(state.theme.borderColor, lineWidth: 1))
                    }
                }
                .buttonStyle(.plain)
                .disabled(state.isScanning)
                .help("Rescan folder (⌘R)")
            }
            .fixedSize()

            Spacer(minLength: 0)

            // Centered Google-Style Capsule Search Pill
            if state.activeSection != .quickFind {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isFocused ? state.theme.accentColor : .secondary)

                    TextField(placeholder, text: $state.filterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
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
                .frame(height: 40)
                .frame(maxWidth: 540)
                .background(state.theme.surfaceBackground, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(
                            isFocused
                                ? state.theme.accentColor.opacity(0.75)
                                : state.theme.borderColor,
                            lineWidth: isFocused ? 1.4 : 1.0
                        )
                )
                .shadow(
                    color: Color.black.opacity(isElevated ? 0.10 : 0.04),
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
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 156)
                .fixedSize()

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
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        state.stagedActions.isEmpty ? state.theme.surfaceBackground : state.theme.accentColor,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(state.stagedActions.isEmpty ? state.theme.borderColor : Color.clear, lineWidth: 1)
                    )
                    .foregroundStyle(state.stagedActions.isEmpty ? Color.primary : state.theme.accentInkColor)
                }
                .buttonStyle(.plain)
                .help("Open Collector Basket (⌘K)")
            }
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(state.theme.canvasBackground)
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

private struct WindowThemeBridge: NSViewRepresentable {
    let theme: AppTheme

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        apply(to: view.window)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window {
            apply(to: window)
        } else {
            DispatchQueue.main.async {
                apply(to: nsView.window)
            }
        }
    }

    private func apply(to window: NSWindow?) {
        guard let window else { return }
        window.backgroundColor = theme.nsCanvasColor
        window.titlebarAppearsTransparent = true
        window.appearance = theme.nsAppearance
    }
}
