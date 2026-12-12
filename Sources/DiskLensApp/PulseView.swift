import SwiftUI
import DiskLensCore

struct PulseView: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let insight = state.topInsight {
                    StorageInsightBanner(insight: insight, state: state)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                // Connected Drives & Hardware Health Deck
                ConnectedDrivesDeck(state: state)

                // Pulse Telemetry Grid
                HStack(alignment: .top, spacing: 16) {
                    PulseStorageMapCard(state: state)
                        .frame(maxWidth: .infinity, minHeight: 430)

                    VStack(spacing: 16) {
                        HStack(spacing: 16) {
                            PulseSafeCleanCard(state: state)
                                .frame(maxWidth: .infinity, minHeight: 207)
                            PulseQuickFindCard(state: state)
                                .frame(maxWidth: .infinity, minHeight: 207)
                        }
                        HStack(spacing: 16) {
                            PulseDuplicatesCard(state: state)
                                .frame(maxWidth: .infinity, minHeight: 207)
                            PulseGrowthAppsCard(state: state)
                                .frame(maxWidth: .infinity, minHeight: 207)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .background(state.theme.canvasBackground)
        .task {
            if state.connectedDrives.isEmpty {
                await state.loadConnectedDrives()
            }
            if state.diffReport == nil {
                await state.loadDiff()
            }
        }
    }
}

// MARK: - Connected Drives & Health Deck

private struct ConnectedDrivesDeck: View {
    @Bindable var state: AppState

    private var selectedDrive: ConnectedDriveInfo? {
        guard !state.connectedDrives.isEmpty else { return nil }
        return state.connectedDrives.first(where: { $0.mountPoint == state.selectedDriveMount }) ?? state.connectedDrives.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.connected.to.line.below.fill")
                        .foregroundStyle(state.theme.accentColor)
                    Text("Connected Drives & Health")
                        .font(.headline)
                    if !state.connectedDrives.isEmpty {
                        Text("\(state.connectedDrives.count)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(state.theme.accentColor.opacity(0.16), in: Capsule())
                            .foregroundStyle(state.theme.accentColor)
                    }
                }

                Spacer()

                Button {
                    Task { await state.loadConnectedDrives() }
                } label: {
                    if state.isLoadingDrives {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh Drives", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.isLoadingDrives)
            }

            if state.isLoadingDrives && state.connectedDrives.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Inspecting mounted volumes, NVMe SMART telemetry & FileVault status…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(state.theme.surfaceTint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else if !state.connectedDrives.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(state.connectedDrives) { drive in
                            let isSelected = selectedDrive?.mountPoint == drive.mountPoint
                            DriveTelemetryCard(drive: drive, isSelected: isSelected, theme: state.theme) {
                                Haptics.tap()
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                    state.selectedDriveMount = drive.mountPoint
                                }
                            }
                        }
                    }
                }

                if let drive = selectedDrive {
                    DriveDiagnosticsDrawer(drive: drive, state: state)
                }
            }
        }
    }
}

private struct DriveTelemetryCard: View {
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
        let usedPct = Int((Double(drive.usedBytes) / total) * 100)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: drive.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                        .font(.title3)
                        .foregroundStyle(isSelected ? theme.accentColor : .secondary)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(drive.volumeName)
                            .font(.callout.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(drive.deviceModel) · \(drive.protocolName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text("\(drive.healthStatus.label) · \(drive.healthScore)/100")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(healthColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(healthColor)
                }

                // Segmented capacity bar: Used / Purgeable / Free
                GeometryReader { geo in
                    let usedRatio = CGFloat(Double(max(0, drive.usedBytes - drive.purgeableBytes)) / total)
                    let purgeRatio = CGFloat(Double(drive.purgeableBytes) / total)
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(theme.accentColor)
                            .frame(width: max(4, geo.size.width * usedRatio))
                        if drive.purgeableBytes > 0 {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(theme.growthColor.opacity(0.85))
                                .frame(width: max(3, geo.size.width * purgeRatio))
                        }
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.primary.opacity(0.10))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 8)

                HStack {
                    Text("\(AppState.formatBytes(drive.availableBytes)) free of \(AppState.formatBytes(drive.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(usedPct)% used")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    TelemetryTag(label: drive.filesystem)
                    TelemetryTag(label: "SMART: \(drive.smartStatus)")
                    if drive.trimSupported == true {
                        TelemetryTag(label: "TRIM: On")
                    }
                    if drive.isFileVaultEnabled {
                        TelemetryTag(label: "FileVault")
                    }
                }
            }
            .padding(16)
            .frame(width: 350, alignment: .leading)
            .background(
                isSelected ? theme.accentColor.opacity(0.11) : theme.surfaceBackground,
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(isSelected ? theme.accentColor : theme.borderColor, lineWidth: isSelected ? 1.5 : 1.0)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct TelemetryTag: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .foregroundStyle(.secondary)
    }
}

private struct DriveDiagnosticsDrawer: View {
    let drive: ConnectedDriveInfo
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(drive.volumeName) Hardware & Health Diagnostics")
                        .font(.callout.weight(.semibold))
                    HStack(spacing: 12) {
                        Text("Mount: \(drive.mountPoint)")
                        Text("Node: \(drive.deviceNode)")
                        Text("Block: \(drive.blockSize) B")
                        if let fw = drive.firmwareRevision, !fw.isEmpty {
                            Text("Firmware: \(fw)")
                        }
                        if drive.purgeableBytes > 0 {
                            Text("Purgeable: \(AppState.formatBytes(drive.purgeableBytes))")
                        }
                    }
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        state.scanDrive(drive)
                    } label: {
                        Label("Scan Drive", systemImage: "scope")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Reveal") {
                        state.revealInFinder(drive.mountPoint)
                    }
                    .controlSize(.small)

                    if drive.isEjectable && drive.mountPoint != "/" {
                        Button("Eject") {
                            state.ejectDrive(drive)
                        }
                        .controlSize(.small)
                    }
                }
            }

            if !drive.healthNotes.isEmpty {
                Divider()
                HStack(spacing: 14) {
                    ForEach(drive.healthNotes.prefix(3), id: \.self) { note in
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.caption2)
                                .foregroundStyle(state.theme.reclaimColor)
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}

// MARK: - Pulse Telemetry Grid

private struct PulseStorageMapCard: View {
    @Bindable var state: AppState
    @State private var hoveredNode: FileNode?

    var body: some View {
        let root = state.scanResult?.rootNode
        let summary = state.scanResult?.summary
        let vol = state.volumeInfo

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Storage Map")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(state.theme.accentColor)
                    if let summary {
                        Text("\(AppState.formatBytes(summary.totalPhysicalBytes)) scanned")
                            .font(.title2.bold().monospacedDigit())
                            .contentTransition(.numericText())
                    } else if state.isScanning {
                        Text("Scanning APFS…")
                            .font(.title2.bold())
                    } else {
                        Text("Ready to scan")
                            .font(.title2.bold())
                    }
                    if let vol {
                        Text("Macintosh HD · \(AppState.formatBytes(vol.volumeAvailableBytes)) free · \(summary?.durationMs ?? 0) ms")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let clones = summary?.cloneSavingsBytes, clones > 0 {
                    Text("\(AppState.formatBytes(clones)) clones saved")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(state.theme.reclaimColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(state.theme.reclaimColor)
                }
            }

            if let root, !root.children.isEmpty {
                PulseMiniSunburst(
                    root: root,
                    sizeMode: state.sizeMode,
                    palette: state.theme.chartPalette,
                    hoveredNode: $hoveredNode
                ) { node in
                    Haptics.tap()
                    state.selectedPath = node.path
                    if node.isDirectory && !node.children.isEmpty {
                        state.zoomPath = node.path
                    }
                    state.activeSection = .spaceMap
                }
                .frame(maxWidth: .infinity, minHeight: 240, maxHeight: 280)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Mapping \(state.scanPath)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Button {
                    Haptics.tap()
                    state.activeSection = .spaceMap
                } label: {
                    Text("Open Space Map")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(state.theme.accentColor, in: Capsule())
                        .foregroundStyle(state.theme.accentInkColor)
                }
                .buttonStyle(.plain)

                Spacer()

                if let top = root?.children.first {
                    Text("Top: \(top.name) (\(AppState.formatBytes(top.physicalBytes)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(22)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}

private struct PulseMiniSunburst: View {
    let root: FileNode
    let sizeMode: SizeMode
    let palette: [Color]
    @Binding var hoveredNode: FileNode?
    let onSelect: (FileNode) -> Void

    private struct Slice {
        let node: FileNode
        let start: Double
        let end: Double
        let color: Color
    }

    private var slices: [Slice] {
        let top = root.children.filter { sizeMode.bytes(for: $0) > 0 }.prefix(12)
        let total = Double(max(1, top.reduce(Int64(0)) { $0 + sizeMode.bytes(for: $1) }))
        var out: [Slice] = []
        var cursor: Double = -Double.pi / 2
        for (idx, child) in top.enumerated() {
            let span = (Double(sizeMode.bytes(for: child)) / total) * (Double.pi * 2)
            guard span > 0.03 else { continue }
            out.append(Slice(
                node: child,
                start: cursor,
                end: cursor + span,
                color: palette[idx % max(1, palette.count)]
            ))
            cursor += span
        }
        return out
    }

    var body: some View {
        GeometryReader { geo in
            let currentSlices = slices
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let rOut = max(44, side * 0.45)
            let rIn = rOut * 0.54
            let display = hoveredNode ?? root

            ZStack {
                Canvas { ctx, _ in
                    for s in currentSlices {
                        let isHov = s.node.path == hoveredNode?.path
                        var p = Path()
                        p.addArc(center: center, radius: rOut + (isHov ? 5 : 0), startAngle: .radians(s.start + 0.015), endAngle: .radians(s.end - 0.015), clockwise: false)
                        p.addArc(center: center, radius: rIn, startAngle: .radians(s.end - 0.015), endAngle: .radians(s.start + 0.015), clockwise: true)
                        p.closeSubpath()
                        ctx.fill(p, with: .color(s.color.opacity(isHov ? 1.0 : 0.84)))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        hoveredNode = hitTest(pt, center: center, rIn: rIn, rOut: rOut, slices: currentSlices)
                    case .ended:
                        hoveredNode = nil
                    }
                }
                .onTapGesture { pt in
                    if let hit = hitTest(pt, center: center, rIn: rIn, rOut: rOut, slices: currentSlices) {
                        onSelect(hit)
                    }
                }

                VStack(spacing: 2) {
                    Text(AppState.formatBytes(sizeMode.bytes(for: display)))
                        .font(.headline.bold().monospacedDigit())
                    Text(display.name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: rIn * 1.65)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func hitTest(_ pt: CGPoint, center: CGPoint, rIn: CGFloat, rOut: CGFloat, slices: [Slice]) -> FileNode? {
        let dx = pt.x - center.x
        let dy = pt.y - center.y
        let d = hypot(dx, dy)
        guard d >= rIn && d <= rOut + 6 else { return nil }
        var angle = atan2(dy, dx)
        if angle < -Double.pi / 2 { angle += Double.pi * 2 }
        return slices.first(where: { angle >= $0.start && angle <= $0.end })?.node
    }
}

private struct PulseSafeCleanCard: View {
    @Bindable var state: AppState

    var body: some View {
        let matches = state.safeToCleanMatches
        let bytes = state.safeToCleanBytes

        VStack(alignment: .leading, spacing: 10) {
            Text("Safe to Clean")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.theme.reclaimColor)

            Text(AppState.formatBytes(bytes))
                .font(.title.bold().monospacedDigit())
                .contentTransition(.numericText())

            if let analogy = AppState.humanScaleAnalogy(for: bytes) {
                Text("\(analogy) · \(matches.count) auditable rule(s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(matches.isEmpty ? "No regenerable caches flagged here." : "\(matches.count) regenerable cache item(s) detected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !matches.isEmpty {
                Text(matches.prefix(2).map(\.rule.name).joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                Haptics.tap()
                state.activeSection = .categories
            } label: {
                Text(matches.isEmpty ? "Open Caches" : "Review \(matches.count) item(s)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(state.theme.reclaimColor.opacity(0.20), in: Capsule())
                    .foregroundStyle(state.theme.reclaimColor)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}

private struct PulseQuickFindCard: View {
    @Bindable var state: AppState

    var body: some View {
        let stats = state.semanticStats

        VStack(alignment: .leading, spacing: 10) {
            Text("Offline Quick Find")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.theme.secondaryAccent)

            Text("\(stats.indexedFileCount.formatted()) docs")
                .font(.title.bold().monospacedDigit())
                .contentTransition(.numericText())

            Text("\(stats.ocrFileCount) OCR images · \(stats.vectorCount) vectors ready")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                quickPill("PDFs", query: "kind:pdf")
                quickPill("OCR", query: "kind:image")
                quickPill("~Invoices", query: "mode:semantic invoice")
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    QuickFindPanelController.shared.toggle(state: state)
                } label: {
                    Text("Press ⌥Space")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(state.theme.secondaryAccent.opacity(0.20), in: Capsule())
                        .foregroundStyle(state.theme.secondaryAccent)
                }
                .buttonStyle(.plain)

                if stats.indexedFileCount == 0 {
                    Button(state.isIndexingSemantic ? "Indexing…" : "Index Docs") {
                        Task { await state.indexDefaultFolders() }
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.borderless)
                    .disabled(state.isIndexingSemantic)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }

    private func quickPill(_ title: String, query: String) -> some View {
        Button(title) {
            Haptics.tap()
            state.pivotToQuickFind(query: query)
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .buttonStyle(.plain)
    }
}

private struct PulseDuplicatesCard: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Duplicates")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.theme.growthColor)

            if let rep = state.duplicateReport {
                Text(AppState.formatBytes(rep.totalReclaimableBytes))
                    .font(.title.bold().monospacedDigit())
                    .contentTransition(.numericText())
                Text("\(rep.totalDuplicateFiles) redundant copies · \(rep.apfsCloneCount) APFS clones")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if state.isScanningDupes {
                Text("Hashing…")
                    .font(.title.bold())
                Text("3-stage SHA-256 + extent check")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("3-Stage SHA-256")
                    .font(.title3.bold())
                Text("Detects exact duplicates while keeping 0 B APFS clones safe.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button {
                Haptics.tap()
                state.activeSection = .duplicates
                if state.duplicateReport == nil && !state.isScanningDupes {
                    Task { await state.runDuplicateScan() }
                }
            } label: {
                Text(state.duplicateReport == nil ? "Scan Duplicates" : "Inspect Groups")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(state.theme.growthColor.opacity(0.20), in: Capsule())
                    .foregroundStyle(state.theme.growthColor)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}

private struct PulseGrowthAppsCard: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("7-Day Growth & Apps")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.theme.accentColor)

            if let diff = state.diffReport {
                let sign = diff.totalDeltaBytes >= 0 ? "+" : ""
                Text("\(sign)\(AppState.formatBytes(diff.totalDeltaBytes))")
                    .font(.title.bold().monospacedDigit())
                Text("\(diff.snapshotCount) SQLite snapshot(s) tracked")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Snapshots & Apps")
                    .font(.title3.bold())
                Text("Track folder spikes and find orphaned Library leftovers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    state.activeSection = .growthDiff
                } label: {
                    Text("Growth Diff")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(state.theme.accentColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(state.theme.accentColor)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.tap()
                    state.activeSection = .appsOrphans
                } label: {
                    Text("Apps & Orphans")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}
