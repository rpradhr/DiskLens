import SwiftUI
import AppKit
import DiskLensCore

struct DuplicatesView: View {
    @Bindable var state: AppState

    private let minSizeChoices: [(label: String, bytes: Int64)] = [
        ("4 KB", 4_096),
        ("100 KB", 102_400),
        ("1 MB", 1_048_576),
        ("10 MB", 10_485_760),
        ("100 MB", 104_857_600)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Controls bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Duplicate File Finder")
                        .font(.title3.weight(.semibold))
                    Text("3-stage SHA-256 + APFS CoW clone verification in \(state.scanPath)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Picker("Min Size", selection: $state.dupeMinSizeBytes) {
                    ForEach(minSizeChoices, id: \.bytes) { choice in
                        Text(choice.label).tag(choice.bytes)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 310)

                Button {
                    Task { await state.runDuplicateScan() }
                } label: {
                    if state.isScanningDupes {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Find Duplicates", systemImage: "doc.on.doc")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.isScanningDupes)

                if let report = state.duplicateReport, report.totalReclaimableBytes > 0 {
                    Button("Stage All Redundant (\(AppState.formatBytes(report.totalReclaimableBytes)))") {
                        stageAllRedundant(report)
                    }
                }
            }
            .padding(16)

            Divider()

            if state.isScanningDupes {
                VStack(spacing: 12) {
                    ProgressView("Hashing candidate duplicates…")
                    Text("Grouping by size → 16 KB partial hash → full SHA-256 + APFS extent check")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report = state.duplicateReport {
                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        DupeKPI(title: "Groups", value: "\(report.groupCount)")
                        DupeKPI(title: "Redundant Copies", value: "\(report.totalDuplicateFiles)")
                        DupeKPI(title: "Reclaimable", value: AppState.formatBytes(report.totalReclaimableBytes), tint: .green)
                        DupeKPI(title: "APFS Clones (0 B)", value: "\(report.apfsCloneCount)")
                        DupeKPI(title: "Scanned", value: "\(report.scannedFilesCount.formatted()) files · \(report.durationMs) ms")
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.06))

                    Divider()

                    if report.groups.isEmpty {
                        ContentUnavailableView(
                            "No Duplicates Found",
                            systemImage: "checkmark.seal",
                            description: Text("No duplicate files ≥ \(AppState.formatBytes(report.minSizeBytes)) found under \(report.rootPath).")
                        )
                    } else {
                        List(report.groups) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("\(AppState.formatBytes(group.fileSizeBytes)) × \(group.files.count) copies")
                                        .font(.headline.monospacedDigit())
                                    Text(String(group.sha256.prefix(12)) + "…")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("Reclaimable: \(AppState.formatBytes(group.reclaimableBytes))")
                                        .font(.callout.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(group.reclaimableBytes > 0 ? .green : .secondary)
                                }

                                ForEach(group.files) { file in
                                    let isStaged = state.stagedPathSet.contains(file.path)
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                                            .resizable()
                                            .frame(width: 18, height: 18)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(file.path)
                                                .font(.callout)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            HStack(spacing: 6) {
                                                Text(AppState.formatBytes(file.physicalBytes) + " physical")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                if file.isSuggestedKeep {
                                                    Text("Suggested Keep")
                                                        .font(.caption2.weight(.semibold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 1)
                                                        .background(Color.green.opacity(0.16), in: Capsule())
                                                        .foregroundStyle(.green)
                                                }
                                                if file.isAPFSClone {
                                                    Text("APFS Clone (0 B)")
                                                        .font(.caption2.weight(.semibold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 1)
                                                        .background(Color.blue.opacity(0.16), in: Capsule())
                                                        .foregroundStyle(.blue)
                                                }
                                            }
                                        }

                                        Spacer()

                                        Button("Reveal") { state.revealInFinder(file.path) }
                                            .controlSize(.small)
                                        Button("Quick Look") { state.quickLook(file.path) }
                                            .controlSize(.small)
                                        if !file.isSuggestedKeep && !file.isAPFSClone {
                                            Button(isStaged ? "Staged" : "Stage") {
                                                state.stage(CollectorAction(
                                                    kind: .trash,
                                                    path: file.path,
                                                    label: "Duplicate: \(file.name)",
                                                    estimatedBytes: file.physicalBytes,
                                                    safetyTier: .safeToPurge
                                                ))
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)
                                            .disabled(isStaged)
                                        }
                                    }
                                    .padding(6)
                                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .listStyle(.inset)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Find Duplicate Files",
                    systemImage: "doc.on.doc",
                    description: Text("Click Find Duplicates to detect identical files and APFS clones in \(state.scanPath).")
                )
            }
        }
    }

    private func stageAllRedundant(_ report: DuplicateScanReport) {
        for group in report.groups {
            for file in group.files where !file.isSuggestedKeep && !file.isAPFSClone {
                state.stage(CollectorAction(
                    kind: .trash,
                    path: file.path,
                    label: "Duplicate: \(file.name)",
                    estimatedBytes: file.physicalBytes,
                    safetyTier: .safeToPurge
                ))
            }
        }
    }
}

private struct DupeKPI: View {
    let title: String
    let value: String
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
        }
    }
}
