import SwiftUI
import AppKit
import DiskLensCore

struct SpaceMapView: View {
    @Bindable var state: AppState

    var body: some View {
        if let zoomed = state.zoomedNode, let selected = state.selectedNode {
            VStack(alignment: .leading, spacing: 14) {
                // Header + Breadcrumbs + Map Mode
                HStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(state.breadcrumbs.enumerated()), id: \.element.path) { idx, crumb in
                                if idx > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    state.zoomPath = crumb.path
                                    state.selectedPath = crumb.path
                                    Haptics.tap()
                                } label: {
                                    Text(crumb.name)
                                        .font(.callout.weight(idx == state.breadcrumbs.count - 1 ? .semibold : .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            idx == state.breadcrumbs.count - 1
                                                ? state.theme.accentColor.opacity(0.14)
                                                : state.theme.surfaceBackground,
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule()
                                                .stroke(state.theme.borderColor, lineWidth: idx == state.breadcrumbs.count - 1 ? 0 : 0.8)
                                        )
                                        .foregroundStyle(idx == state.breadcrumbs.count - 1 ? state.theme.accentColor : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    Picker("Map Mode", selection: $state.mapMode) {
                        ForEach(MapMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                    .fixedSize()
                }

                if let rootNode = state.scanResult?.rootNode,
                   !state.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let matches = AppState.searchNodes(in: rootNode, query: state.filterQuery, limit: 25)
                    SpaceMapSearchResultsStrip(matches: matches, state: state)
                }

                // Hero Centerpiece Card (Calm 2-Column Architecture — zero 3rd-column squeeze)
                VStack(spacing: 0) {
                    switch state.mapMode {
                    case .sunburst:
                        let crumbs = state.breadcrumbs
                        HStack(spacing: 24) {
                            NativeSunburstView(
                                root: zoomed,
                                sizeMode: state.sizeMode,
                                selectedPath: selected.path,
                                palette: state.theme.chartPalette,
                                surfaceBackground: state.theme.surfaceBackground,
                                canGoUp: crumbs.count > 1,
                                onGoUp: {
                                    if crumbs.count >= 2 {
                                        let parent = crumbs[crumbs.count - 2]
                                        state.zoomPath = parent.path
                                        state.selectedPath = parent.path
                                        Haptics.tap()
                                    }
                                },
                                onSelect: { state.selectedPath = $0.path },
                                onDrillDown: { node in
                                    state.selectedPath = node.path
                                    if node.isDirectory && !node.children.isEmpty {
                                        state.zoomPath = node.path
                                        Haptics.tap()
                                    }
                                }
                            )
                            .frame(minWidth: 280, idealWidth: 330, maxWidth: 360, minHeight: 270)

                            CalmCenterpieceInspector(node: selected, zoomedRoot: zoomed, state: state)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(22)

                    case .treemap:
                        VStack(spacing: 0) {
                            NativeTreemapView(
                                root: zoomed,
                                sizeMode: state.sizeMode,
                                selectedPath: selected.path,
                                surfaceBackground: state.theme.surfaceBackground,
                                onSelect: { state.selectedPath = $0.path },
                                onDrillDown: { node in
                                    state.selectedPath = node.path
                                    if node.isDirectory && !node.children.isEmpty {
                                        state.zoomPath = node.path
                                    }
                                }
                            )
                            .frame(minHeight: 250)

                            Divider()
                            CompactSelectionActionBar(node: selected, state: state)
                        }

                    case .browser:
                        VStack(spacing: 0) {
                            NativeFolderListView(
                                root: zoomed,
                                sizeMode: state.sizeMode,
                                selectedPath: selected.path,
                                theme: state.theme,
                                onSelect: { state.selectedPath = $0.path },
                                onDrillDown: { node in
                                    state.selectedPath = node.path
                                    if node.isDirectory && !node.children.isEmpty {
                                        state.zoomPath = node.path
                                    }
                                }
                            )
                            .frame(minHeight: 250)

                            Divider()
                            CompactSelectionActionBar(node: selected, state: state)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(state.theme.borderColor, lineWidth: 1)
                )

                // Bottom Visual Filmstrip — Heaviest Targets
                VisualFilmstripSection(zoomed: zoomed, selectedPath: selected.path, state: state)
            }
            .padding(20)
            .background(state.theme.canvasBackground)
        } else if state.isScanning {
            VStack(spacing: 12) {
                ProgressView("Scanning APFS volume…")
                Text(state.scanPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(state.theme.canvasBackground)
        } else {
            ContentUnavailableView("No Scan Loaded", systemImage: "internaldrive", description: Text("Choose a folder and click Scan to explore disk usage."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(state.theme.canvasBackground)
        }
    }
}

// MARK: - Calm Centerpiece Inspector

private struct CalmCenterpieceInspector: View {
    let node: FileNode
    let zoomedRoot: FileNode
    @Bindable var state: AppState

    private var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if node.path.hasPrefix(home) {
            return "~" + node.path.dropFirst(home.count)
        }
        return node.path
    }

    private var sharePercent: Double {
        let total = Double(max(Int64(1), state.sizeMode.bytes(for: zoomedRoot)))
        return min(100, Double(state.sizeMode.bytes(for: node)) / total * 100)
    }

    var body: some View {
        let actionKind: CollectorActionKind = node.evictOnly ? .evict : .trash
        let isStaged = state.stagedPathSet.contains(node.path)

        VStack(alignment: .leading, spacing: 14) {
            // Kind & Safety Tier Pills
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                    .resizable()
                    .frame(width: 24, height: 24)

                Text(node.isDirectory ? "Folder · \(node.fileCount.formatted()) items" : "File")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(state.theme.sidebarBackground, in: Capsule())
                    .foregroundStyle(.secondary)

                if let tier = node.safetyTier {
                    Text(tier.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(state.theme.reclaimColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(state.theme.reclaimColor)
                }

                Spacer()

                Text(String(format: "%.1f%% of view", sharePercent))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            // Title & Shortened Path
            VStack(alignment: .leading, spacing: 4) {
                Text(node.name)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                    .lineLimit(2)

                Text(displayPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            // Metrics Row
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppState.formatBytes(state.sizeMode.bytes(for: node)))
                        .font(.system(size: 26, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())

                    if let analogy = AppState.humanScaleAnalogy(for: node.physicalBytes) {
                        Text(analogy)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    MetricChip(label: "Physical", value: AppState.formatBytes(node.physicalBytes), theme: state.theme)
                    MetricChip(label: "Logical", value: AppState.formatBytes(node.logicalBytes), theme: state.theme)
                    if node.cloneSavingsBytes > 0 {
                        MetricChip(
                            label: "Clone Saved",
                            value: AppState.formatBytes(node.cloneSavingsBytes),
                            theme: state.theme,
                            accent: state.theme.reclaimColor
                        )
                    }
                }
            }

            if let reason = node.ruleReason {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(state.theme.accentColor)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(state.theme.sidebarBackground.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Primary Action Row
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    if isStaged {
                        state.unstage(path: node.path, kind: actionKind)
                    } else {
                        state.stage(CollectorAction(
                            kind: actionKind,
                            path: node.path,
                            label: node.ruleName ?? node.name,
                            estimatedBytes: node.physicalBytes,
                            safetyTier: node.safetyTier
                        ))
                    }
                } label: {
                    Label(
                        isStaged ? "Staged in Collector" : (node.evictOnly ? "Stage Evict Local Copy" : "Stage for Trash"),
                        systemImage: isStaged ? "checkmark.circle.fill" : "trash"
                    )
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(isStaged ? state.theme.reclaimColor : state.theme.accentColor, in: Capsule())
                    .foregroundStyle(isStaged ? state.theme.reclaimInkColor : state.theme.accentInkColor)
                }
                .buttonStyle(.plain)

                if node.isDirectory && !node.children.isEmpty && node.path != zoomedRoot.path {
                    Button {
                        Haptics.tap()
                        state.zoomPath = node.path
                        state.selectedPath = node.children.first?.path ?? node.path
                    } label: {
                        Label("Open Folder", systemImage: "arrow.down.right.circle")
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(state.theme.sidebarBackground, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button("Reveal in Finder") {
                    state.revealInFinder(node.path)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                if !node.isDirectory {
                    Button("Quick Look") {
                        state.quickLook(node.path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }
        }
    }
}

private struct MetricChip: View {
    let label: String
    let value: String
    let theme: AppTheme
    var accent: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(accent ?? .primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.sidebarBackground.opacity(0.8), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct CompactSelectionActionBar: View {
    let node: FileNode
    @Bindable var state: AppState

    var body: some View {
        let actionKind: CollectorActionKind = node.evictOnly ? .evict : .trash
        let isStaged = state.stagedPathSet.contains(node.path)

        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                .resizable()
                .frame(width: 20, height: 20)

            Text(node.name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)

            Text(AppState.formatBytes(state.sizeMode.bytes(for: node)))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Button("Reveal in Finder") {
                state.revealInFinder(node.path)
            }
            .controlSize(.small)

            Button {
                Haptics.tap()
                if isStaged {
                    state.unstage(path: node.path, kind: actionKind)
                } else {
                    state.stage(CollectorAction(
                        kind: actionKind,
                        path: node.path,
                        label: node.ruleName ?? node.name,
                        estimatedBytes: node.physicalBytes,
                        safetyTier: node.safetyTier
                    ))
                }
            } label: {
                Label(isStaged ? "Staged" : "Stage", systemImage: isStaged ? "checkmark" : "trash")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(isStaged ? state.theme.reclaimColor : state.theme.accentColor, in: Capsule())
                    .foregroundStyle(isStaged ? state.theme.reclaimInkColor : state.theme.accentInkColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Bottom Visual Filmstrip

private struct VisualFilmstripSection: View {
    let zoomed: FileNode
    let selectedPath: String
    @Bindable var state: AppState

    var body: some View {
        let items = Array(zoomed.children.filter { state.sizeMode.bytes(for: $0) > 0 }.prefix(12))
        let totalBytes = Double(max(Int64(1), state.sizeMode.bytes(for: zoomed)))
        let palette = state.theme.chartPalette

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("VISUAL FILMSTRIP — HEAVIEST TARGETS")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Click to inspect · Double-click folder to drill down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if items.isEmpty {
                Text("No child items in this folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(items.enumerated()), id: \.element.path) { idx, child in
                            let color = palette[idx % max(1, palette.count)]
                            let pct = Int(round((Double(state.sizeMode.bytes(for: child)) / totalBytes) * 100))
                            FilmstripItemCard(
                                node: child,
                                accentDot: color,
                                sharePercent: pct,
                                isSelected: child.path == selectedPath,
                                state: state
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

private struct FilmstripItemCard: View {
    let node: FileNode
    let accentDot: Color
    let sharePercent: Int
    let isSelected: Bool
    @Bindable var state: AppState

    var body: some View {
        let actionKind: CollectorActionKind = node.evictOnly ? .evict : .trash
        let isStaged = state.stagedPathSet.contains(node.path)
        let bytes = state.sizeMode.bytes(for: node)

        VStack(alignment: .leading, spacing: 10) {
            // Top Thumbnail Strip
            HStack(spacing: 8) {
                Circle()
                    .fill(accentDot)
                    .frame(width: 10, height: 10)

                Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                    .resizable()
                    .frame(width: 18, height: 18)

                Spacer()

                Text("\(max(1, sharePercent))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(state.theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Name & Size
            VStack(alignment: .leading, spacing: 2) {
                Text(node.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)

                Text("\(AppState.formatBytes(bytes)) · \(node.ruleName ?? (node.isDirectory ? "\(node.fileCount.formatted()) items" : "File"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // 1-Click Stage Toggle
            Button {
                Haptics.tap()
                if isStaged {
                    state.unstage(path: node.path, kind: actionKind)
                } else {
                    state.stage(CollectorAction(
                        kind: actionKind,
                        path: node.path,
                        label: node.ruleName ?? node.name,
                        estimatedBytes: node.physicalBytes,
                        safetyTier: node.safetyTier
                    ))
                }
            } label: {
                Text(isStaged ? "✓ Staged" : "+ Stage")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        isStaged ? state.theme.accentColor : state.theme.sidebarBackground,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .foregroundStyle(isStaged ? state.theme.accentInkColor : .primary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 206)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSelected ? state.theme.accentColor : state.theme.borderColor, lineWidth: isSelected ? 1.8 : 1.0)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            state.selectedPath = node.path
            if node.isDirectory && !node.children.isEmpty {
                state.zoomPath = node.path
                Haptics.tap()
            }
        }
        .onTapGesture(count: 1) {
            state.selectedPath = node.path
            Haptics.tap()
        }
    }
}

// MARK: - Native Sunburst Canvas

private struct SunburstArc: Identifiable {
    var id: String { node.path }
    let node: FileNode
    let depth: Int
    let startAngle: Double
    let endAngle: Double
    let innerRadiusRatio: CGFloat
    let outerRadiusRatio: CGFloat
    let color: Color
}

private struct NativeSunburstView: View {
    let root: FileNode
    let sizeMode: SizeMode
    let selectedPath: String
    let palette: [Color]
    let surfaceBackground: Color
    let canGoUp: Bool
    let onGoUp: () -> Void
    let onSelect: (FileNode) -> Void
    let onDrillDown: (FileNode) -> Void

    @State private var hoveredNode: FileNode?

    private var arcs: [SunburstArc] {
        var result: [SunburstArc] = []

        func addChildren(of parent: FileNode, depth: Int, startAngle: Double, span: Double, colorIndex: Int?) {
            guard depth <= 3 else { return }
            let children = parent.children.filter { sizeMode.bytes(for: $0) > 0 }.prefix(28)
            var cursor = startAngle
            let innerRatio: CGFloat = depth == 1 ? 0.34 : (depth == 2 ? 0.56 : 0.77)
            let outerRatio: CGFloat = depth == 1 ? 0.54 : (depth == 2 ? 0.75 : 0.94)

            for (idx, child) in children.enumerated() {
                let childBytes = Double(sizeMode.bytes(for: child))
                let parentBytes = Double(max(1, sizeMode.bytes(for: parent)))
                let childSpan = span * (childBytes / parentBytes)
                guard childSpan > 0.025 else { continue }
                let ci = colorIndex ?? (idx % max(1, palette.count))
                let color = palette[ci].opacity(depth == 1 ? 0.92 : (depth == 2 ? 0.72 : 0.54))

                result.append(SunburstArc(
                    node: child,
                    depth: depth,
                    startAngle: cursor,
                    endAngle: cursor + childSpan,
                    innerRadiusRatio: innerRatio,
                    outerRadiusRatio: outerRatio,
                    color: color
                ))

                if child.isDirectory && !child.children.isEmpty && childSpan > 0.09 {
                    addChildren(of: child, depth: depth + 1, startAngle: cursor, span: childSpan, colorIndex: ci)
                }
                cursor += childSpan
            }
        }

        addChildren(of: root, depth: 1, startAngle: -.pi / 2, span: .pi * 2, colorIndex: nil)
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let currentArcs = arcs
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let maxR = max(60, size * 0.46)
            let displayNode = hoveredNode ?? root

            ZStack {
                Canvas { ctx, _ in
                    for arc in currentArcs {
                        let isHov = arc.node.path == hoveredNode?.path
                        let isSel = arc.node.path == selectedPath || isHov
                        let rIn = maxR * arc.innerRadiusRatio
                        let rOut = maxR * arc.outerRadiusRatio + (isHov ? 5 : 0)
                        var path = Path()
                        path.addArc(center: center, radius: rOut, startAngle: .radians(arc.startAngle), endAngle: .radians(arc.endAngle), clockwise: false)
                        path.addArc(center: center, radius: rIn, startAngle: .radians(arc.endAngle), endAngle: .radians(arc.startAngle), clockwise: true)
                        path.closeSubpath()

                        ctx.fill(path, with: .color(arc.color))
                        ctx.stroke(
                            path,
                            with: .color(isSel ? .primary : surfaceBackground),
                            lineWidth: isSel ? 2.2 : 1.0
                        )
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        let next = hitTest(point: pt, center: center, maxR: maxR, arcs: currentArcs)
                        if next?.path != hoveredNode?.path {
                            hoveredNode = next
                            if next != nil { Haptics.tap() }
                        }
                    case .ended:
                        hoveredNode = nil
                    }
                }
                .onTapGesture { pt in
                    if let hit = hitTest(point: pt, center: center, maxR: maxR, arcs: currentArcs) {
                        if hit.path == selectedPath && hit.isDirectory && !hit.children.isEmpty {
                            onDrillDown(hit)
                        } else {
                            onSelect(hit)
                        }
                    } else if canGoUp {
                        let dist = hypot(pt.x - center.x, pt.y - center.y)
                        if dist < maxR * 0.34 {
                            onGoUp()
                        }
                    }
                }

                VStack(spacing: 3) {
                    Text(AppState.formatBytes(sizeMode.bytes(for: displayNode)))
                        .font(.title3.bold().monospacedDigit())
                        .contentTransition(.numericText())
                    Text(displayNode.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: maxR * 0.56)
                    if let hov = hoveredNode {
                        let pct = Double(sizeMode.bytes(for: hov)) / Double(max(1, sizeMode.bytes(for: root))) * 100
                        Text(String(format: "%.1f%%", pct))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else if canGoUp {
                        Text("← Click center to go up")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func hitTest(point: CGPoint, center: CGPoint, maxR: CGFloat, arcs: [SunburstArc]) -> FileNode? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let dist = hypot(dx, dy)
        let ratio = dist / maxR
        var angle = atan2(dy, dx)
        if angle < -.pi / 2 { angle += .pi * 2 }

        for arc in arcs {
            if ratio >= arc.innerRadiusRatio && ratio <= arc.outerRadiusRatio &&
                angle >= arc.startAngle && angle <= arc.endAngle {
                return arc.node
            }
        }
        return nil
    }
}

// MARK: - Native Age-Coded Treemap

private struct TreemapTile: Identifiable {
    var id: String { node.path }
    let node: FileNode
    let rect: CGRect
    let color: Color
}

private struct NativeTreemapView: View {
    let root: FileNode
    let sizeMode: SizeMode
    let selectedPath: String
    let surfaceBackground: Color
    let onSelect: (FileNode) -> Void
    let onDrillDown: (FileNode) -> Void

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let tiles = computeTiles(in: CGRect(origin: .zero, size: geo.size))
                ZStack(alignment: .topLeading) {
                    ForEach(tiles) { tile in
                        let isSel = tile.node.path == selectedPath
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(tile.color.opacity(0.86))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(isSel ? Color.primary : surfaceBackground, lineWidth: isSel ? 2.5 : 1)
                                )
                            if tile.rect.width > 76 && tile.rect.height > 36 {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tile.node.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if tile.rect.height > 54 {
                                        Text(AppState.formatBytes(sizeMode.bytes(for: tile.node)))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.9))
                                    }
                                }
                                .padding(6)
                            }
                        }
                        .frame(width: max(0, tile.rect.width - 2), height: max(0, tile.rect.height - 2))
                        .position(x: tile.rect.midX, y: tile.rect.midY)
                        .onTapGesture(count: 2) {
                            onDrillDown(tile.node)
                        }
                        .onTapGesture(count: 1) {
                            onSelect(tile.node)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            HStack(spacing: 16) {
                AgeLegendDot(color: .teal, label: "< 7 days")
                AgeLegendDot(color: .blue, label: "7–30 days")
                AgeLegendDot(color: .orange, label: "30–90 days")
                AgeLegendDot(color: .purple, label: "> 90 days")
                Spacer()
                Text("Double-click folder to drill down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private func computeTiles(in bounds: CGRect) -> [TreemapTile] {
        let items = root.children.filter { sizeMode.bytes(for: $0) > 0 }.prefix(40)
        guard !items.isEmpty, bounds.width > 10, bounds.height > 10 else { return [] }
        var tiles: [TreemapTile] = []
        var remaining = bounds
        var remainingBytes = Double(items.reduce(Int64(0)) { $0 + sizeMode.bytes(for: $1) })
        let now = Date().timeIntervalSince1970

        for item in items {
            let bytes = Double(sizeMode.bytes(for: item))
            guard remainingBytes > 0 else { break }
            let fraction = bytes / remainingBytes
            let tileRect: CGRect
            if remaining.width >= remaining.height {
                let w = remaining.width * fraction
                tileRect = CGRect(x: remaining.minX, y: remaining.minY, width: w, height: remaining.height)
                remaining = CGRect(x: remaining.minX + w, y: remaining.minY, width: remaining.width - w, height: remaining.height)
            } else {
                let h = remaining.height * fraction
                tileRect = CGRect(x: remaining.minX, y: remaining.minY, width: remaining.width, height: h)
                remaining = CGRect(x: remaining.minX, y: remaining.minY + h, width: remaining.width, height: remaining.height - h)
            }
            remainingBytes -= bytes
            tiles.append(TreemapTile(node: item, rect: tileRect, color: ageColor(for: item, now: now)))
        }
        return tiles
    }

    private func ageColor(for node: FileNode, now: TimeInterval) -> Color {
        guard let ts = node.lastModifiedAt ?? node.lastAccessedAt else { return .blue }
        let days = (now - ts) / 86_400
        if days < 7 { return .teal }
        if days < 30 { return .blue }
        if days < 90 { return .orange }
        return .purple
    }
}

private struct AgeLegendDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Native Browser List

private struct NativeFolderListView: View {
    let root: FileNode
    let sizeMode: SizeMode
    let selectedPath: String
    let theme: AppTheme
    let onSelect: (FileNode) -> Void
    let onDrillDown: (FileNode) -> Void

    var body: some View {
        let total = max(Int64(1), sizeMode.bytes(for: root))
        List(root.children, id: \.path) { child in
            let bytes = sizeMode.bytes(for: child)
            let isSelected = child.path == selectedPath
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: child.path))
                    .resizable()
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(child.name)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                    if let ruleName = child.ruleName {
                        Text(ruleName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                ProgressView(value: Double(bytes), total: Double(total))
                    .frame(width: 90)

                Text(AppState.formatBytes(bytes))
                    .font(.callout.monospacedDigit())
                    .frame(width: 82, alignment: .trailing)

                if child.isDirectory && !child.children.isEmpty {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .listRowBackground(isSelected ? theme.accentColor.opacity(0.14) : Color.clear)
            .onTapGesture(count: 2) {
                onDrillDown(child)
            }
            .onTapGesture(count: 1) {
                onSelect(child)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(theme.surfaceBackground)
    }
}

// MARK: - Search Results Strip

private struct SpaceMapSearchResultsStrip: View {
    let matches: [FileNode]
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Matches in scan: \(matches.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if matches.isEmpty {
                    Button("Search entire Mac in Quick Find →") {
                        state.pivotToQuickFind()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            if !matches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(matches, id: \.path) { node in
                            Button {
                                state.selectedPath = node.path
                                if node.isDirectory && !node.children.isEmpty {
                                    state.zoomPath = node.path
                                } else {
                                    let parent = URL(fileURLWithPath: node.path).deletingLastPathComponent().path
                                    if let root = state.scanResult?.rootNode,
                                       AppState.findNode(in: root, path: parent) != nil {
                                        state.zoomPath = parent
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                                        .resizable()
                                        .frame(width: 14, height: 14)
                                    Text(node.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Text(AppState.formatBytes(state.sizeMode.bytes(for: node)))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    state.selectedPath == node.path
                                        ? state.theme.accentColor.opacity(0.18)
                                        : state.theme.sidebarBackground,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(state.theme.surfaceBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(state.theme.borderColor, lineWidth: 1)
        )
    }
}
