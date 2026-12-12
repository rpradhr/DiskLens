import SwiftUI
import AppKit
import DiskLensCore

// MARK: - Smart Categories

struct SmartCategoriesView: View {
    @Bindable var state: AppState
    @State private var selectedCategory: RuleCategory?

    var body: some View {
        let matches = state.scanResult?.categoryMatches ?? []
        let q = state.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let queryFiltered = q.isEmpty ? matches : matches.filter {
            $0.rule.name.lowercased().contains(q)
                || $0.matchedPath.lowercased().contains(q)
                || $0.rule.plainEnglishReason.lowercased().contains(q)
                || $0.rule.category.rawValue.lowercased().contains(q)
        }
        let filtered = selectedCategory == nil ? queryFiltered : queryFiltered.filter { $0.rule.category == selectedCategory }

        VStack(spacing: 0) {
            HStack {
                Text("Detected Caches & Bloat")
                    .font(.title3.weight(.semibold))
                Spacer()
                Picker("Category", selection: $selectedCategory) {
                    Text("All").tag(RuleCategory?.none)
                    ForEach(RuleCategory.allCases, id: \.self) { cat in
                        Text(cat.rawValue.capitalized).tag(RuleCategory?.some(cat))
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 440)
            }
            .padding(16)

            Divider()

            if !queryFiltered.isEmpty {
                CategoryFootprintChart(
                    matches: queryFiltered,
                    selectedCategory: $selectedCategory,
                    palette: state.theme.chartPalette
                )
                Divider()
            }

            if filtered.isEmpty {
                ContentUnavailableView("No Matching Caches", systemImage: "sparkles", description: Text("No matching developer, AI, or cloud caches detected under \(state.scanPath)."))
            } else {
                List(filtered) { match in
                    let isStaged = state.stagedPathSet.contains(match.matchedPath)
                    let kind: CollectorActionKind = match.rule.evictOnly ? .evict : .trash
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(match.rule.name)
                                    .font(.headline)
                                Text(match.rule.safetyTier.label)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                            Text(match.matchedPath)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(match.rule.plainEnglishReason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 6) {
                            Text(AppState.formatBytes(match.physicalBytes))
                                .font(.headline.monospacedDigit())
                            HStack(spacing: 6) {
                                Button("Inspect") { state.inspectFolderInSpaceMap(match.matchedPath) }
                                    .controlSize(.small)
                                Button("Reveal") { state.revealInFinder(match.matchedPath) }
                                    .controlSize(.small)
                                Button(isStaged ? "Staged" : (match.rule.evictOnly ? "Evict" : "Stage")) {
                                    state.stage(CollectorAction(
                                        kind: kind,
                                        path: match.matchedPath,
                                        label: match.rule.name,
                                        estimatedBytes: match.physicalBytes,
                                        safetyTier: match.rule.safetyTier
                                    ))
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(isStaged)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(state.theme.surfaceBackground)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .background(state.theme.canvasBackground)
            }
        }
        .background(state.theme.canvasBackground)
    }
}

private struct CategoryFootprintChart: View {
    let matches: [RuleMatch]
    @Binding var selectedCategory: RuleCategory?
    let palette: [Color]

    var body: some View {
        let grouped = RuleCategory.allCases.enumerated().compactMap { idx, cat -> (cat: RuleCategory, bytes: Int64, count: Int, color: Color)? in
            let items = matches.filter { $0.rule.category == cat }
            guard !items.isEmpty else { return nil }
            let bytes = items.reduce(Int64(0)) { $0 + $1.physicalBytes }
            return (cat, bytes, items.count, palette[idx % max(1, palette.count)])
        }.sorted { $0.bytes > $1.bytes }

        let total = max(Int64(1), grouped.reduce(0) { $0 + $1.bytes })

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Category Footprint (\(AppState.formatBytes(total)))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedCategory != nil {
                    Button("All Categories") {
                        selectedCategory = nil
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(grouped, id: \.cat) { item in
                        let w = max(6, geo.size.width * CGFloat(Double(item.bytes) / Double(total)))
                        let isSelected = selectedCategory == nil || selectedCategory == item.cat
                        RoundedRectangle(cornerRadius: 4)
                            .fill(item.color.opacity(isSelected ? 0.92 : 0.25))
                            .frame(width: w)
                            .onTapGesture {
                                selectedCategory = selectedCategory == item.cat ? nil : item.cat
                            }
                    }
                }
            }
            .frame(height: 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(grouped, id: \.cat) { item in
                        let isSel = selectedCategory == item.cat
                        Button {
                            selectedCategory = isSel ? nil : item.cat
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 8, height: 8)
                                Text(item.cat.rawValue.capitalized)
                                    .font(.caption.weight(.medium))
                                Text("\(AppState.formatBytes(item.bytes)) (\(item.count))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(isSel ? item.color.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.04))
    }
}

// MARK: - Growth Diff

struct GrowthDiffView: View {
    @Bindable var state: AppState
    @State private var selectedDiffPath: String?
    private let windows = ["24h", "7d", "30d", "90d"]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Storage Growth Diff")
                        .font(.title3.weight(.semibold))
                    if let rep = state.diffReport {
                        Text("\(rep.snapshotCount) snapshot(s) · Net change: \(rep.totalDeltaBytes >= 0 ? "+" : "")\(AppState.formatBytes(rep.totalDeltaBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Picker("Window", selection: $state.diffWindow) {
                    ForEach(windows, id: \.self) { w in
                        Text(w).tag(w)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)
                .onChange(of: state.diffWindow) { _, _ in
                    selectedDiffPath = nil
                    Task { await state.loadDiff() }
                }
            }
            .padding(16)

            Divider()

            if let rep = state.diffReport {
                let q = state.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let queryFiltered = q.isEmpty ? rep.entries : rep.entries.filter {
                    $0.name.lowercased().contains(q)
                        || $0.path.lowercased().contains(q)
                        || ($0.ruleName?.lowercased().contains(q) ?? false)
                }
                let displayed = selectedDiffPath == nil ? queryFiltered : queryFiltered.filter { $0.path == selectedDiffPath }

                if rep.entries.isEmpty {
                    ContentUnavailableView("No Growth Diff Yet", systemImage: "chart.line.uptrend.xyaxis", description: Text("Run at least two scans over time to compare directory growth."))
                } else {
                    if !queryFiltered.isEmpty {
                        DivergingGrowthChart(
                            entries: queryFiltered,
                            selectedPath: $selectedDiffPath,
                            theme: state.theme
                        )
                        Divider()
                    }

                    if displayed.isEmpty {
                        ContentUnavailableView("No Matching Growth Entries", systemImage: "line.3.horizontal.decrease.circle", description: Text("Clear the filter to see all growth entries."))
                    } else {
                        List(displayed) { entry in
                            let isStaged = state.stagedPathSet.contains(entry.path)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).font(.headline)
                                    Text(entry.path).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(entry.deltaBytes >= 0 ? "+" : "")\(AppState.formatBytes(entry.deltaBytes))")
                                        .font(.callout.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(entry.deltaBytes > 0 ? .orange : .green)
                                    Text("\(String(format: "%.1f", entry.percentChange))%")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Button("Inspect") {
                                    state.inspectFolderInSpaceMap(entry.path)
                                }
                                .controlSize(.small)
                                Button(isStaged ? "Staged" : "Stage") {
                                    state.stage(CollectorAction(
                                        kind: .trash,
                                        path: entry.path,
                                        label: entry.ruleName ?? entry.name,
                                        estimatedBytes: entry.currentBytes,
                                        safetyTier: entry.safetyTier
                                    ))
                                }
                                .controlSize(.small)
                                .disabled(isStaged)
                            }
                            .padding(.vertical, 4)
                            .listRowBackground(state.theme.surfaceBackground)
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .background(state.theme.canvasBackground)
                    }
                }
            } else {
                ProgressView("Loading growth history…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(state.theme.canvasBackground)
    }
}

private struct DivergingGrowthChart: View {
    let entries: [GrowthDiffEntry]
    @Binding var selectedPath: String?
    let theme: AppTheme

    var body: some View {
        let top = Array(entries.sorted { abs($0.deltaBytes) > abs($1.deltaBytes) }.prefix(8))
        let maxAbs = max(Int64(1), top.map { abs($0.deltaBytes) }.max() ?? 1)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Top Storage Changes (Shrunk ← 0 → Grew)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedPath != nil {
                    Button("Show All") { selectedPath = nil }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }

            ForEach(top) { entry in
                let isSel = selectedPath == entry.path
                let ratio = Double(abs(entry.deltaBytes)) / Double(maxAbs)
                let isGrowth = entry.deltaBytes >= 0
                Button {
                    selectedPath = isSel ? nil : entry.path
                    Haptics.tap()
                } label: {
                    HStack(spacing: 8) {
                        Text(entry.name)
                            .font(.caption)
                            .lineLimit(1)
                            .frame(width: 150, alignment: .leading)

                        GeometryReader { geo in
                            let half = geo.size.width / 2
                            let barW = max(4, (half - 4) * CGFloat(ratio))
                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(Color.secondary.opacity(0.25))
                                    .frame(width: 1, height: 12)
                                    .offset(x: half)
                                if isGrowth {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(isSel ? theme.accentColor : theme.growthColor.opacity(0.85))
                                        .frame(width: barW, height: 10)
                                        .offset(x: half + 2)
                                } else {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(isSel ? theme.accentColor : theme.reclaimColor.opacity(0.85))
                                        .frame(width: barW, height: 10)
                                        .offset(x: half - 2 - barW)
                                }
                            }
                        }
                        .frame(height: 12)

                        Text("\(isGrowth ? "+" : "")\(AppState.formatBytes(entry.deltaBytes))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(isGrowth ? theme.growthColor : theme.reclaimColor)
                            .frame(width: 82, alignment: .trailing)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(isSel ? theme.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.surfaceTint)
    }
}

// MARK: - Apps & Orphans

struct AppsOrphansView: View {
    @Bindable var state: AppState
    @State private var mode = 0
    @State private var selectedAppBundleId: String?
    @State private var selectedOrphanCategory: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Installed Apps & Orphaned Leftovers")
                    .font(.title3.weight(.semibold))
                Spacer()
                Picker("View", selection: $mode) {
                    Text("Installed Apps (\(state.appsReport?.apps.count ?? 0))").tag(0)
                    Text("Orphans (\(state.appsReport?.orphans.count ?? 0))").tag(1)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 320)

                Button {
                    Task { await state.loadAppsAndOrphans(force: true) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(state.isLoadingApps)
            }
            .padding(16)

            Divider()

            if state.isLoadingApps && state.appsReport == nil {
                ProgressView("Scanning installed apps and Library leftovers…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let rep = state.appsReport {
                let q = state.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                if mode == 0 {
                    let queryApps = q.isEmpty ? rep.apps : rep.apps.filter {
                        $0.name.lowercased().contains(q) || $0.bundleId.lowercased().contains(q)
                    }
                    let displayedApps = selectedAppBundleId == nil ? queryApps : queryApps.filter { $0.bundleId == selectedAppBundleId }

                    if !queryApps.isEmpty {
                        TopAppsFootprintChart(
                            apps: queryApps,
                            selectedBundleId: $selectedAppBundleId,
                            theme: state.theme
                        )
                        Divider()
                    }

                    if displayedApps.isEmpty {
                        ContentUnavailableView("No Matching Apps", systemImage: "app.badge", description: Text("Clear the search filter to view all installed apps."))
                    } else {
                        List(displayedApps) { app in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.appPath))
                                        .resizable()
                                        .frame(width: 28, height: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(app.name) \(app.version ?? "")")
                                            .font(.headline)
                                        Text("\(app.bundleId) · \(app.associatedPaths.count) Library artifact(s)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(AppState.formatBytes(app.totalBytes))
                                            .font(.callout.weight(.semibold).monospacedDigit())
                                        Text("App: \(AppState.formatBytes(app.appBytes)) · Library: \(AppState.formatBytes(max(0, app.totalBytes - app.appBytes)))")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Button("Reveal") { state.revealInFinder(app.appPath) }
                                        .controlSize(.small)
                                }

                                if selectedAppBundleId == app.bundleId && !app.associatedPaths.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(app.associatedPaths) { artifact in
                                            HStack {
                                                Text("[\(artifact.kind)] \(artifact.path)")
                                                    .font(.caption2.monospaced())
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Spacer()
                                                Text(AppState.formatBytes(artifact.physicalBytes))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                Button("Reveal") { state.revealInFinder(artifact.path) }
                                                    .controlSize(.mini)
                                            }
                                        }
                                    }
                                    .padding(.leading, 38)
                                }
                            }
                            .padding(.vertical, 4)
                            .listRowBackground(state.theme.surfaceBackground)
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .background(state.theme.canvasBackground)
                    }
                } else if rep.orphans.isEmpty {
                    ContentUnavailableView("No Orphans Found", systemImage: "checkmark.circle", description: Text("No orphaned app caches or support folders detected."))
                } else {
                    let queryOrphans = q.isEmpty ? rep.orphans : rep.orphans.filter {
                        $0.name.lowercased().contains(q)
                            || $0.path.lowercased().contains(q)
                            || $0.category.lowercased().contains(q)
                    }
                    let displayedOrphans = selectedOrphanCategory == nil ? queryOrphans : queryOrphans.filter { $0.category == selectedOrphanCategory }

                    if !queryOrphans.isEmpty {
                        OrphanCategoryChart(
                            orphans: queryOrphans,
                            selectedCategory: $selectedOrphanCategory,
                            palette: state.theme.chartPalette
                        )
                        Divider()
                    }

                    if displayedOrphans.isEmpty {
                        ContentUnavailableView("No Matching Orphans", systemImage: "line.3.horizontal.decrease.circle", description: Text("Clear the filter to view all orphaned leftovers."))
                    } else {
                        List(displayedOrphans) { orphan in
                            let isStaged = state.stagedPathSet.contains(orphan.path)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(orphan.name) [\(orphan.category)]")
                                        .font(.headline)
                                    Text(orphan.path)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(AppState.formatBytes(orphan.physicalBytes))
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                Button("Inspect") { state.inspectFolderInSpaceMap(orphan.path) }
                                    .controlSize(.small)
                                Button("Reveal") { state.revealInFinder(orphan.path) }
                                    .controlSize(.small)
                                Button(isStaged ? "Staged" : "Stage") {
                                    state.stage(CollectorAction(
                                        kind: .trash,
                                        path: orphan.path,
                                        label: "Orphan: \(orphan.name)",
                                        estimatedBytes: orphan.physicalBytes,
                                        safetyTier: .safeToPurge
                                    ))
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(isStaged)
                            }
                            .padding(.vertical, 4)
                            .listRowBackground(state.theme.surfaceBackground)
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .background(state.theme.canvasBackground)
                    }
                }
            }
        }
        .background(state.theme.canvasBackground)
    }
}

private struct TopAppsFootprintChart: View {
    let apps: [AppBundleInfo]
    @Binding var selectedBundleId: String?
    let theme: AppTheme

    var body: some View {
        let top = Array(apps.sorted { $0.totalBytes > $1.totalBytes }.prefix(7))
        let maxBytes = max(Int64(1), top.first?.totalBytes ?? 1)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Heaviest Apps (App Bundle vs ~/Library Data)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedBundleId != nil {
                    Button("Show All Apps") { selectedBundleId = nil }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }

            ForEach(top) { app in
                let isSel = selectedBundleId == app.bundleId
                let libBytes = max(Int64(0), app.totalBytes - app.appBytes)
                let appRatio = Double(app.appBytes) / Double(maxBytes)
                let libRatio = Double(libBytes) / Double(maxBytes)
                Button {
                    selectedBundleId = isSel ? nil : app.bundleId
                    Haptics.tap()
                } label: {
                    HStack(spacing: 8) {
                        Text(app.name)
                            .font(.caption)
                            .lineLimit(1)
                            .frame(width: 150, alignment: .leading)
                        GeometryReader { geo in
                            HStack(spacing: 1) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(isSel ? theme.accentColor : theme.secondaryAccent.opacity(0.85))
                                    .frame(width: max(4, geo.size.width * CGFloat(appRatio)))
                                if libBytes > 0 {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(theme.growthColor.opacity(0.85))
                                        .frame(width: max(3, geo.size.width * CGFloat(libRatio)))
                                }
                            }
                        }
                        .frame(height: 10)
                        Text(AppState.formatBytes(app.totalBytes))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .trailing)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(isSel ? theme.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.sidebarBackground.opacity(0.55))
    }
}

private struct OrphanCategoryChart: View {
    let orphans: [OrphanItem]
    @Binding var selectedCategory: String?
    let palette: [Color]

    var body: some View {
        let grouped = Dictionary(grouping: orphans, by: \.category)
            .map { (cat: $0.key, bytes: $0.value.reduce(Int64(0)) { $0 + $1.physicalBytes }, count: $0.value.count) }
            .sorted { $0.bytes > $1.bytes }
        let maxBytes = max(Int64(1), grouped.first?.bytes ?? 1)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Orphaned Leftovers by Library Category")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedCategory != nil {
                    Button("Show All") { selectedCategory = nil }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }

            ForEach(Array(grouped.prefix(6).enumerated()), id: \.element.cat) { idx, item in
                let isSel = selectedCategory == item.cat
                let color = palette[idx % max(1, palette.count)]
                let ratio = Double(item.bytes) / Double(maxBytes)
                Button {
                    selectedCategory = isSel ? nil : item.cat
                } label: {
                    HStack(spacing: 8) {
                        Text("\(item.cat) (\(item.count))")
                            .font(.caption)
                            .lineLimit(1)
                            .frame(width: 170, alignment: .leading)
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(color.opacity(isSel || selectedCategory == nil ? 0.85 : 0.3))
                                .frame(width: max(6, geo.size.width * CGFloat(ratio)))
                        }
                        .frame(height: 10)
                        Text(AppState.formatBytes(item.bytes))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .trailing)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(isSel ? color.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.04))
    }
}

// MARK: - Collector Sheet

struct CollectorSheetView: View {
    @Bindable var state: AppState
    @State private var confirmPermanent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Collector Basket (Trash-First Dry Run)")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Close") { state.isCollectorPresented = false }
            }

            if state.stagedActions.isEmpty {
                ContentUnavailableView("Basket is Empty", systemImage: "trash", description: Text("Stage files, caches, or duplicate copies from any view to review them safely here."))
                    .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                Toggle("Skip Trash (Permanent Delete — Irreversible)", isOn: $state.skipTrash)
                    .onChange(of: state.skipTrash) { _, newVal in
                        if !newVal { confirmPermanent = false }
                        state.refreshDryRun()
                    }

                if state.skipTrash {
                    Toggle("I confirm permanent deletion without Trash recovery", isOn: $confirmPermanent)
                        .foregroundStyle(.red)
                }

                List {
                    Section("Staged Items (\(state.stagedActions.count))") {
                        ForEach(state.stagedActions) { action in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(action.label).font(.callout.weight(.medium))
                                    Text(action.path).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(AppState.formatBytes(action.estimatedBytes)).monospacedDigit()
                                Button("Remove") {
                                    state.unstage(path: action.path, kind: action.kind)
                                    state.refreshDryRun()
                                }
                                .controlSize(.small)
                            }
                            .listRowBackground(state.theme.surfaceBackground)
                        }
                    }

                    if let dry = state.dryRunReport, !dry.blockedActions.isEmpty {
                        Section("Blocked by Safety Guard (\(dry.blockedActions.count))") {
                            ForEach(dry.blockedActions) { blocked in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(blocked.path).font(.caption.monospaced()).foregroundStyle(.red)
                                    Text(blocked.reason).font(.caption).foregroundStyle(.secondary)
                                }
                                .listRowBackground(state.theme.surfaceBackground)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(state.theme.surfaceBackground)
                .frame(minHeight: 240)

                HStack {
                    Button("Clear All") {
                        state.stagedActions.removeAll()
                        state.refreshDryRun()
                    }
                    Spacer()
                    let approvedCount = state.dryRunReport?.approvedActions.count ?? 0
                    let est = state.dryRunReport?.totalEstimatedBytes ?? state.totalStagedBytes
                    if let analogy = AppState.humanScaleAnalogy(for: est) {
                        Text(analogy)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await state.executeCollector(confirmPermanent: confirmPermanent) }
                    } label: {
                        if state.isExecutingCollector {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Execute \(approvedCount) Action(s) · \(AppState.formatBytes(est))")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(state.skipTrash ? .red : .accentColor)
                    .disabled(approvedCount == 0 || state.isExecutingCollector || (state.skipTrash && !confirmPermanent))
                }
            }
        }
        .padding(20)
        .frame(width: 720, height: 520)
        .background(state.theme.canvasBackground)
        .preferredColorScheme(state.theme.defaultColorScheme)
        .onAppear {
            state.refreshDryRun()
        }
    }
}
