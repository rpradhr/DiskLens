import SwiftUI
import AppKit
import DiskLensCore

struct QuickFindView: View {
    @Bindable var state: AppState
    var onClosePanel: (() -> Void)? = nil

    @State private var activeFilterChip: String = ""
    @FocusState private var isSearchFocused: Bool

    private let filterChips: [(label: String, prefix: String)] = [
        ("All", ""),
        ("PDF", "kind:pdf"),
        ("Images", "kind:image"),
        ("Code", "kind:code"),
        ("Apps", "kind:app"),
        (">10 MB", ">10MB")
    ]

    private var selectedItem: QuickFindResultItem? {
        guard let results = state.quickFindReport?.results else { return nil }
        return results.first(where: { $0.path == state.selectedQuickFindPath }) ?? results.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search header
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    TextField("Search files, apps, or try kind:pdf, ext:swift, >10MB…", text: $state.quickFindQuery)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($isSearchFocused)
                        .onSubmit {
                            if let item = selectedItem {
                                state.openFile(item.path)
                                onClosePanel?()
                            } else {
                                Task { await state.runQuickFind() }
                            }
                        }

                    if state.isSearchingQuickFind {
                        ProgressView().controlSize(.small)
                    } else if !state.quickFindQuery.isEmpty {
                        Button {
                            state.quickFindQuery = ""
                            state.quickFindReport = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Toggle("This folder only", isOn: $state.quickFindScopeToFolder)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                }

                HStack(spacing: 8) {
                    ForEach(filterChips, id: \.label) { chip in
                        let isSelected = activeFilterChip == chip.prefix
                        Button(chip.label) {
                            applyChip(chip.prefix)
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected ? .accentColor : .secondary)
                        .controlSize(.small)
                    }

                    Spacer()

                    if let rep = state.quickFindReport {
                        Text("\(rep.totalCount) match(es) · \(rep.durationMs) ms")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)

            Divider()

            // Results + Inspector
            if let report = state.quickFindReport {
                if report.results.isEmpty {
                    ContentUnavailableView(
                        "No Matching Files",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Try another keyword or clear active kind/size filters.")
                    )
                } else {
                    HSplitView {
                        List(report.results, selection: $state.selectedQuickFindPath) { item in
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Text(item.directory)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(item.isDirectory ? "Folder" : AppState.formatBytes(item.physicalBytes))
                                        .font(.caption.monospacedDigit())
                                    Text(item.matchReason)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                            .tag(item.path)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                state.openFile(item.path)
                                onClosePanel?()
                            }
                            .onTapGesture(count: 1) {
                                state.selectedQuickFindPath = item.path
                            }
                        }
                        .listStyle(.inset)
                        .frame(minWidth: 320, maxWidth: .infinity)

                        if let item = selectedItem {
                            QuickFindInspector(item: item, state: state, onClosePanel: onClosePanel)
                                .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "Instant Quick Find",
                    systemImage: "magnifyingglass",
                    description: Text("Search across your Mac via Spotlight metadata and APFS fast scan. Supports kind:pdf, ext:swift, and >10MB.")
                )
            }
        }
        .onAppear {
            isSearchFocused = true
        }
        .task(id: "\(state.quickFindQuery)|\(state.quickFindScopeToFolder)") {
            let q = state.quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else {
                state.quickFindReport = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            await state.runQuickFind()
        }
    }

    private func applyChip(_ prefix: String) {
        activeFilterChip = prefix
        let tokens = state.quickFindQuery
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.lowercased().hasPrefix("kind:") && !$0.hasPrefix(">") }
        let combined = prefix.isEmpty ? tokens : [prefix] + tokens
        state.quickFindQuery = combined.joined(separator: " ")
    }
}

private struct QuickFindInspector: View {
    let item: QuickFindResultItem
    let state: AppState
    var onClosePanel: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                        .resizable()
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.headline)
                            .lineLimit(2)
                        Text(item.matchReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(item.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                Divider()

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("Physical").foregroundStyle(.secondary)
                        Text(item.isDirectory ? "Folder" : AppState.formatBytes(item.physicalBytes)).bold().monospacedDigit()
                    }
                    GridRow {
                        Text("Logical").foregroundStyle(.secondary)
                        Text(item.isDirectory ? "-" : AppState.formatBytes(item.logicalBytes)).monospacedDigit()
                    }
                    if let ts = item.lastModifiedAt {
                        GridRow {
                            Text("Modified").foregroundStyle(.secondary)
                            Text(Date(timeIntervalSince1970: ts).formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
                .font(.caption)

                Divider()

                VStack(spacing: 8) {
                    Button {
                        state.openFile(item.path)
                        onClosePanel?()
                    } label: {
                        Label("Open (Return)", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        onClosePanel?()
                        state.sendToOpenDialog(item.path)
                    } label: {
                        Label("Send to Open Dialog", systemImage: "arrow.right.doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }

                    HStack {
                        Button("Quick Look") { state.quickLook(item.path) }
                        Button("Reveal") { state.revealInFinder(item.path) }
                        Button("Copy Path") { state.copyPath(item.path) }
                    }
                    .controlSize(.small)

                    Button("Inspect Folder in Space Map") {
                        let target = item.isDirectory ? item.path : item.directory
                        state.inspectFolderInSpaceMap(target)
                        onClosePanel?()
                    }
                    .controlSize(.small)
                }
            }
            .padding(14)
        }
        .background(.background)
    }
}
