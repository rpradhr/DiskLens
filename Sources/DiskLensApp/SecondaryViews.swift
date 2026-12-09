import SwiftUI
import AppKit
import DiskLensCore

// MARK: - Smart Categories

struct SmartCategoriesView: View {
    @Bindable var state: AppState
    @State private var selectedCategory: RuleCategory?

    var body: some View {
        let matches = state.scanResult?.categoryMatches ?? []
        let filtered = selectedCategory == nil ? matches : matches.filter { $0.rule.category == selectedCategory }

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
                .pickerStyle(.segmented)
                .frame(width: 440)
            }
            .padding(16)

            Divider()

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
                }
                .listStyle(.inset)
            }
        }
    }
}

// MARK: - Growth Diff

struct GrowthDiffView: View {
    @Bindable var state: AppState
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
                .pickerStyle(.segmented)
                .frame(width: 240)
                .onChange(of: state.diffWindow) { _, _ in
                    Task { await state.loadDiff() }
                }
            }
            .padding(16)

            Divider()

            if let rep = state.diffReport {
                if rep.entries.isEmpty {
                    ContentUnavailableView("No Growth Diff Yet", systemImage: "chart.line.uptrend.xyaxis", description: Text("Run at least two scans over time to compare directory growth."))
                } else {
                    List(rep.entries) { entry in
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
                    }
                    .listStyle(.inset)
                }
            } else {
                ProgressView("Loading growth history…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Apps & Orphans

struct AppsOrphansView: View {
    @Bindable var state: AppState
    @State private var mode = 0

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
                if mode == 0 {
                    List(rep.apps) { app in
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
                                Text("App: \(AppState.formatBytes(app.appBytes))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Button("Reveal") { state.revealInFinder(app.appPath) }
                                .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                    .listStyle(.inset)
                } else if rep.orphans.isEmpty {
                    ContentUnavailableView("No Orphans Found", systemImage: "checkmark.circle", description: Text("No orphaned app caches or support folders detected."))
                } else {
                    List(rep.orphans) { orphan in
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
                    }
                    .listStyle(.inset)
                }
            }
        }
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
                        }
                    }

                    if let dry = state.dryRunReport, !dry.blockedActions.isEmpty {
                        Section("Blocked by Safety Guard (\(dry.blockedActions.count))") {
                            ForEach(dry.blockedActions) { blocked in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(blocked.path).font(.caption.monospaced()).foregroundStyle(.red)
                                    Text(blocked.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(minHeight: 240)

                HStack {
                    Button("Clear All") {
                        state.stagedActions.removeAll()
                        state.refreshDryRun()
                    }
                    Spacer()
                    let approvedCount = state.dryRunReport?.approvedActions.count ?? 0
                    let est = state.dryRunReport?.totalEstimatedBytes ?? state.totalStagedBytes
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
        .onAppear {
            state.refreshDryRun()
        }
    }
}
