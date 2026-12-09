import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case strata = "Strata"
    case graphite = "Graphite"
    case indigoStudio = "Indigo Studio"
    case amberSignal = "Amber Signal"
    case emeraldAPFS = "Emerald APFS"

    var id: String { rawValue }

    var accentColor: Color {
        switch self {
        case .strata:
            return Color(red: 0.23, green: 0.51, blue: 0.96)
        case .graphite:
            return Color(red: 0.42, green: 0.46, blue: 0.52)
        case .indigoStudio:
            return Color(red: 0.36, green: 0.34, blue: 0.90)
        case .amberSignal:
            return Color(red: 0.85, green: 0.47, blue: 0.12)
        case .emeraldAPFS:
            return Color(red: 0.08, green: 0.65, blue: 0.52)
        }
    }

    var chartPalette: [Color] {
        switch self {
        case .strata:
            return [.blue, .teal, .indigo, .orange, .purple, .mint, .cyan, .pink]
        case .graphite:
            return [
                Color(white: 0.34), Color(white: 0.46), Color(white: 0.58),
                Color(red: 0.38, green: 0.45, blue: 0.53),
                Color(red: 0.48, green: 0.53, blue: 0.58),
                Color(white: 0.66),
                Color(red: 0.31, green: 0.39, blue: 0.47),
                Color(white: 0.52)
            ]
        case .indigoStudio:
            return [.indigo, .purple, .blue, .cyan, Color(red: 0.58, green: 0.32, blue: 0.88), .teal, .mint, .pink]
        case .amberSignal:
            return [.orange, Color(red: 0.85, green: 0.35, blue: 0.18), .yellow, .brown, .red, .teal, .indigo, .mint]
        case .emeraldAPFS:
            return [.teal, .mint, .green, .cyan, .blue, Color(red: 0.12, green: 0.55, blue: 0.48), .indigo, .orange]
        }
    }
}
