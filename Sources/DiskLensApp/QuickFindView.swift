import SwiftUI
import AppKit
import PDFKit
import DiskLensCore

struct QuickFindView: View {
    @Bindable var state: AppState
    var onClosePanel: (() -> Void)? = nil

    @State private var activeFilterChip: String = ""
    @State private var selectedSourceReason: String?
    @State private var isSearchHovered: Bool = false
    @FocusState private var isSearchFocused: Bool

    private let filterChips: [(label: String, prefix: String)] = [
        ("All", ""),
        ("PDF", "kind:pdf"),
        ("Images", "kind:image"),
        ("Code", "kind:code"),
        ("Apps", "kind:app"),
        (">10 MB", ">10MB"),
        ("Semantic", "mode:semantic")
    ]

    private var filteredResults: [QuickFindResultItem] {
        guard let results = state.quickFindReport?.results else { return [] }
        guard let selectedSourceReason else { return results }
        return results.filter { $0.matchReason == selectedSourceReason }
    }

    private var selectedItem: QuickFindResultItem? {
        let results = filteredResults
        return results.first(where: { $0.path == state.selectedQuickFindPath }) ?? results.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search header (Google-style elevated capsule pill)
            VStack(spacing: 12) {
                let isElevated = isSearchFocused || isSearchHovered
                let isSemanticActive = state.quickFindQuery.lowercased().contains("mode:semantic")
                    || state.quickFindQuery.trimmingCharacters(in: .whitespaces).hasPrefix("~")

                HStack {
                    Spacer(minLength: 0)

                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isSearchFocused ? state.theme.accentColor : .secondary)

                        TextField("Search files, OCR screenshots, PDFs, or concepts (~query)…", text: $state.quickFindQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16))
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
                                state.selectedQuickFindPath = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear search")
                        }

                        Divider()
                            .frame(height: 18)

                        Button {
                            Haptics.tap()
                            applyChip(isSemanticActive ? "" : "mode:semantic")
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(isSemanticActive ? state.theme.accentColor : .secondary)
                                .padding(6)
                                .background(isSemanticActive ? state.theme.accentColor.opacity(0.14) : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Semantic Search (mode:semantic)")

                        Button {
                            Haptics.tap()
                            state.quickFindScopeToFolder.toggle()
                        } label: {
                            Image(systemName: state.quickFindScopeToFolder ? "folder.fill" : "folder")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(state.quickFindScopeToFolder ? state.theme.accentColor : .secondary)
                                .padding(6)
                                .background(state.quickFindScopeToFolder ? state.theme.accentColor.opacity(0.14) : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(state.quickFindScopeToFolder ? "Searching current folder only (click for whole Mac)" : "Searching whole Mac (click for current folder only)")
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .frame(maxWidth: 740)
                    .background(state.theme.surfaceBackground, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(
                                isSearchFocused
                                    ? state.theme.accentColor.opacity(0.75)
                                    : state.theme.borderColor,
                                lineWidth: isSearchFocused ? 1.5 : 1.0
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(isElevated ? 0.14 : 0.06),
                        radius: isElevated ? 12 : 5,
                        x: 0,
                        y: isElevated ? 4 : 2
                    )
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.15)) {
                            isSearchHovered = hovering
                        }
                    }

                    Spacer(minLength: 0)
                }

                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    ForEach(filterChips, id: \.label) { chip in
                        let isSelected = activeFilterChip == chip.prefix
                        Button(chip.label) {
                            applyChip(chip.prefix)
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected ? state.theme.accentColor : .secondary)
                        .controlSize(.small)
                    }
                    if let rep = state.quickFindReport {
                        Text("· \(rep.totalCount) match(es) · \(rep.durationMs) ms")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(state.theme.sidebarBackground.opacity(0.55))

            Divider()

            // Results + Inspector
            if let report = state.quickFindReport {
                if report.results.isEmpty {
                    ContentUnavailableView(
                        "No Matching Files",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Try another keyword, clear kind/size filters, or index a folder below for PDF/OCR/semantic search.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    QuickFindSourceDistributionBar(
                        results: report.results,
                        selectedReason: $selectedSourceReason,
                        colorForReason: badgeColor(for:)
                    )
                    Divider()

                    HSplitView {
                        List(filteredResults, selection: $state.selectedQuickFindPath) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                    .resizable()
                                    .frame(width: 24, height: 24)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Text(item.directory)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                    if let snippet = item.snippet, !snippet.isEmpty {
                                        Text(snippet)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                            .padding(.top, 1)
                                    }
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(item.isDirectory ? "Folder" : AppState.formatBytes(item.physicalBytes))
                                        .font(.caption.monospacedDigit())
                                    Text(item.matchReason)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(badgeColor(for: item.matchReason).opacity(0.16), in: Capsule())
                                        .foregroundStyle(badgeColor(for: item.matchReason))
                                }
                            }
                            .padding(.vertical, 3)
                            .tag(item.path)
                            .listRowBackground(
                                state.selectedQuickFindPath == item.path
                                    ? state.theme.accentColor.opacity(0.14)
                                    : state.theme.surfaceBackground
                            )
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
                        .scrollContentBackground(.hidden)
                        .background(state.theme.canvasBackground)
                        .frame(minWidth: 340, maxWidth: .infinity)

                        if let item = selectedItem {
                            QuickFindInspector(item: item, state: state, onClosePanel: onClosePanel)
                                .frame(minWidth: 270, idealWidth: 310, maxWidth: 370)
                        }
                    }
                }
            } else {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 38))
                        .foregroundStyle(state.theme.accentGradient)
                    Text("Instant Hybrid Quick Find")
                        .font(.title3.weight(.semibold))
                    Text("Fuses Spotlight metadata, APFS fast scan, Vision OCR, PDF text, and on-device semantic embeddings.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 480)

                    HStack(spacing: 8) {
                        starterChip("Large PDFs", query: "kind:pdf >5MB", icon: "doc.richtext")
                        starterChip("Huge Videos", query: "kind:video >100MB", icon: "film")
                        starterChip("Screenshots", query: "kind:image screenshot", icon: "camera.viewfinder")
                        starterChip("Swift Code", query: "ext:swift", icon: "swift")
                        starterChip("Apps", query: "kind:app", icon: "app.dashed")
                        starterChip("~Invoices", query: "mode:semantic invoice", icon: "brain.head.profile")
                    }
                    Spacer()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            // Semantic Index & Keyboard Footer
            HStack(spacing: 10) {
                if state.isIndexingSemantic {
                    ProgressView().controlSize(.small)
                    if let prog = state.semanticProgress {
                        Text("Indexing \(prog.currentFile ?? "") (\(prog.indexedFiles) updated, \(prog.ocrFiles) OCR)…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Indexing Documents, Desktop & Downloads (PDF + Vision OCR + Embeddings)…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Image(systemName: "brain.head.profile")
                        .font(.caption)
                        .foregroundStyle(state.theme.accentColor)
                    Text("Index: \(state.semanticStats.indexedFileCount) docs · \(state.semanticStats.ocrFileCount) OCR · \(state.semanticStats.vectorCount) vectors")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if onClosePanel != nil {
                    Text("↑↓ Navigate · ↵ Open · ⌥Space Toggle · Esc Close")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Button("Index Folder…") {
                    state.chooseFolderToIndex()
                }
                .controlSize(.small)
                .disabled(state.isIndexingSemantic)

                Button("Index Docs & Desktop") {
                    Task { await state.indexDefaultFolders() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.isIndexingSemantic)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(state.theme.sidebarBackground)
        }
        .background(state.theme.canvasBackground)
        .tint(state.theme.accentColor)
        .onAppear {
            isSearchFocused = true
            state.refreshSemanticStats()
        }
        .onChange(of: state.quickFindFocusNonce) { _, _ in
            isSearchFocused = true
        }
        .onChange(of: state.quickFindQuery) { _, _ in
            selectedSourceReason = nil
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.escape) {
            if let onClosePanel {
                onClosePanel()
                return .handled
            }
            return .ignored
        }
        .task(id: "\(state.quickFindQuery)|\(state.quickFindScopeToFolder)") {
            let q = state.quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else {
                state.quickFindReport = nil
                state.selectedQuickFindPath = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            await state.runQuickFind()
        }
    }

    private func moveSelection(delta: Int) {
        let results = filteredResults
        guard !results.isEmpty else { return }
        if let current = state.selectedQuickFindPath,
           let idx = results.firstIndex(where: { $0.path == current }) {
            let nextIdx = max(0, min(results.count - 1, idx + delta))
            state.selectedQuickFindPath = results[nextIdx].path
        } else {
            state.selectedQuickFindPath = results.first?.path
        }
    }

    private func applyChip(_ prefix: String) {
        activeFilterChip = prefix
        let tokens = state.quickFindQuery
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.lowercased().hasPrefix("kind:") && !$0.hasPrefix(">") && $0.lowercased() != "mode:semantic" }
        let combined = prefix.isEmpty ? tokens : [prefix] + tokens
        state.quickFindQuery = combined.joined(separator: " ")
    }

    private func starterChip(_ label: String, query: String, icon: String) -> some View {
        Button {
            Haptics.tap()
            state.quickFindQuery = query
        } label: {
            Label(label, systemImage: icon)
                .font(.caption.weight(.medium))
        }
        .buttonStyle(.bordered)
        .tint(state.theme.accentColor)
        .controlSize(.small)
    }

    private func badgeColor(for reason: String) -> Color {
        switch reason {
        case "OCR Text": return state.theme.growthColor
        case "PDF Text": return .red
        case "Semantic": return state.theme.secondaryAccent
        case "Full Text": return state.theme.reclaimColor
        default: return state.theme.accentColor
        }
    }
}

private struct QuickFindSourceDistributionBar: View {
    let results: [QuickFindResultItem]
    @Binding var selectedReason: String?
    let colorForReason: (String) -> Color

    var body: some View {
        let grouped = Dictionary(grouping: results, by: \.matchReason)
            .map { (reason: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
        let total = max(1, results.count)

        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(grouped, id: \.reason) { item in
                        let w = max(6, geo.size.width * CGFloat(Double(item.count) / Double(total)))
                        let isSel = selectedReason == nil || selectedReason == item.reason
                        RoundedRectangle(cornerRadius: 3)
                            .fill(colorForReason(item.reason).opacity(isSel ? 0.9 : 0.25))
                            .frame(width: w)
                            .onTapGesture {
                                selectedReason = selectedReason == item.reason ? nil : item.reason
                            }
                    }
                }
            }
            .frame(height: 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(grouped, id: \.reason) { item in
                        let isSel = selectedReason == item.reason
                        let color = colorForReason(item.reason)
                        Button {
                            selectedReason = isSel ? nil : item.reason
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(color).frame(width: 7, height: 7)
                                Text("\(item.reason) (\(item.count))")
                                    .font(.caption2.weight(.medium))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(isSel ? color.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.04))
    }
}

private struct QuickFindInspector: View {
    let item: QuickFindResultItem
    let state: AppState
    var onClosePanel: (() -> Void)?

    @State private var previewImage: NSImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                        .resizable()
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.headline)
                            .lineLimit(2)
                        Text(item.matchReason)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if let previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(.separator, lineWidth: 0.5)
                        )
                }

                if let snippet = item.snippet, !snippet.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Matched Context")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(snippet)
                            .font(.caption)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                Text(item.path)
                    .font(.caption2.monospaced())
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
        .background(state.theme.surfaceBackground)
        .task(id: item.path) {
            previewImage = nil
            let path = item.path
            let isDir = item.isDirectory
            guard !isDir else { return }
            let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
            let loaded = await Task.detached(priority: .utility) { () -> NSImage? in
                if DocumentTextExtractor.supportedImageExtensions.contains(ext) {
                    return NSImage(contentsOfFile: path)
                }
                if ext == "pdf", let doc = PDFDocument(url: URL(fileURLWithPath: path)), let page = doc.page(at: 0) {
                    return page.thumbnail(of: NSSize(width: 480, height: 320), for: .mediaBox)
                }
                return nil
            }.value
            if !Task.isCancelled {
                previewImage = loaded
            }
        }
    }
}
