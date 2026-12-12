import SwiftUI

struct ThemeStudioPopover: View {
    @Bindable var state: AppState

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Theme Studio")
                        .font(.headline)
                    Text("7 curated light & dark palettes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(state.theme.family.rawValue)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(state.theme.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(state.theme.accentColor)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(ThemeFamily.allCases) { family in
                        let themes = AppTheme.allCases.filter { $0.family == family }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(family.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(themes) { theme in
                                    let isSelected = state.theme == theme
                                    Button {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                            state.theme = theme
                                        }
                                        Haptics.tap()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 5) {
                                                ZStack {
                                                    Circle()
                                                        .fill(theme.canvasBackground)
                                                    Circle()
                                                        .trim(from: 0, to: 0.5)
                                                        .fill(theme.accentColor)
                                                }
                                                .frame(width: 14, height: 14)
                                                .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 0.75))

                                                ForEach(Array(theme.previewSwatches.dropFirst(2).enumerated()), id: \.offset) { _, swatch in
                                                    Circle()
                                                        .fill(swatch)
                                                        .frame(width: 9, height: 9)
                                                }
                                                Spacer()
                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.caption)
                                                        .foregroundStyle(theme.accentColor)
                                                }
                                            }
                                            Text(theme.rawValue)
                                                .font(.callout.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text(theme.subtitle)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            isSelected ? theme.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(isSelected ? theme.accentColor : Color.secondary.opacity(0.16), lineWidth: isSelected ? 1.5 : 0.75)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .frame(maxHeight: 380)
        }
        .padding(16)
        .frame(width: 440)
        .background(state.theme.surfaceBackground)
        .preferredColorScheme(state.theme.defaultColorScheme)
    }
}

struct StorageInsightBanner: View {
    let insight: StorageInsight
    @Bindable var state: AppState

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: insight.icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(state.theme.accentColor)

            Text(insight.message)
                .font(.caption.weight(.medium))
                .lineLimit(1)

            Spacer()

            if let label = insight.actionLabel {
                Button(label) {
                    state.performInsightAction(insight)
                }
                .buttonStyle(.bordered)
                .tint(state.theme.accentColor)
                .controlSize(.small)
            }

            Button {
                state.dismissedInsightID = insight.id
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(state.theme.surfaceTint)
    }
}

struct SparkleBurstOverlay: View {
    let trigger: Int
    let palette: [Color]

    @State private var burstStart: Date?

    private struct Particle {
        let angle: Double
        let speed: Double
        let size: CGFloat
        let colorIndex: Int
        let spin: Double
    }

    private static let particles: [Particle] = (0..<36).map { i in
        let angle = (Double(i) / 36.0) * (.pi * 2.0) + Double(i % 3) * 0.14
        let speed = 90.0 + Double((i * 37) % 180)
        let size = CGFloat(5 + (i % 5))
        return Particle(angle: angle, speed: speed, size: size, colorIndex: i, spin: Double((i % 7) - 3))
    }

    var body: some View {
        Group {
            if let start = burstStart {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(start)
                    let duration = 1.5
                    if elapsed < duration {
                        Canvas { ctx, size in
                            let progress = elapsed / duration
                            let alpha = max(0, 1.0 - progress * progress)
                            let origin = CGPoint(x: size.width * 0.5, y: size.height * 0.28)
                            let gravity = 240.0 * elapsed * elapsed

                            for p in Self.particles {
                                let dist = p.speed * elapsed
                                let x = origin.x + cos(p.angle) * dist
                                let y = origin.y + sin(p.angle) * dist * 0.72 + gravity
                                let color = palette[p.colorIndex % max(1, palette.count)].opacity(alpha)
                                let rect = CGRect(x: x - p.size / 2, y: y - p.size / 2, width: p.size, height: p.size)
                                let path = Path(roundedRect: rect, cornerRadius: p.size * 0.35)
                                ctx.fill(path, with: .color(color))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .onChange(of: trigger) { _, newVal in
            guard newVal > 0 else { return }
            burstStart = Date()
            Task {
                try? await Task.sleep(for: .milliseconds(1600))
                burstStart = nil
            }
        }
    }
}
