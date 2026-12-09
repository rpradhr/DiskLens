import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ThemeFamily: String, CaseIterable, Identifiable {
    case apple = "Apple Native 2026"
    case google = "Google 2026"
    case editorial = "Editorial Studio"

    var id: String { rawValue }
}

enum AppTheme: String, CaseIterable, Identifiable {
    // Apple Native 2026
    case liquidGlass = "Liquid Glass"
    case desertTitanium = "Desert Titanium"
    case appleIntelligence = "Apple Intelligence"
    case proMonochrome = "Pro Monochrome"

    // Google 2026
    case materialExpressive = "Material 3 Expressive"
    case geminiAurora = "Gemini Aurora"
    case pixelSage = "Pixel Sage"

    // Editorial Studio
    case nordicPaper = "Nordic Paper"
    case tokyoSlate = "Tokyo Slate"

    var id: String { rawValue }

    init(persistedRawValue: String) {
        if let exact = AppTheme(rawValue: persistedRawValue) {
            self = exact
            return
        }
        switch persistedRawValue {
        case "Strata": self = .liquidGlass
        case "Graphite": self = .proMonochrome
        case "Indigo Studio": self = .geminiAurora
        case "Amber Signal": self = .desertTitanium
        case "Emerald APFS": self = .pixelSage
        default: self = .liquidGlass
        }
    }

    var family: ThemeFamily {
        switch self {
        case .liquidGlass, .desertTitanium, .appleIntelligence, .proMonochrome:
            return .apple
        case .materialExpressive, .geminiAurora, .pixelSage:
            return .google
        case .nordicPaper, .tokyoSlate:
            return .editorial
        }
    }

    var subtitle: String {
        switch self {
        case .liquidGlass: return "Glacial cobalt & translucent cyan"
        case .desertTitanium: return "Warm titanium gold & slate"
        case .appleIntelligence: return "Prism magenta, indigo & coral"
        case .proMonochrome: return "Anodized graphite precision"
        case .materialExpressive: return "Google Blue, emerald & marigold"
        case .geminiAurora: return "Sapphire, cosmic violet & cyan"
        case .pixelSage: return "Eucalyptus sage & warm sandstone"
        case .nordicPaper: return "Vermilion, Prussian blue & ochre"
        case .tokyoSlate: return "Electric cyan, mint & orchid"
        }
    }

    var accentColor: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.04, green: 0.52, blue: 1.00)
        case .desertTitanium: return Color(red: 0.77, green: 0.64, blue: 0.49)
        case .appleIntelligence: return Color(red: 0.85, green: 0.27, blue: 0.94)
        case .proMonochrome: return Color(red: 0.44, green: 0.48, blue: 0.55)
        case .materialExpressive: return Color(red: 0.10, green: 0.45, blue: 0.91)
        case .geminiAurora: return Color(red: 0.26, green: 0.52, blue: 0.96)
        case .pixelSage: return Color(red: 0.24, green: 0.48, blue: 0.39)
        case .nordicPaper: return Color(red: 0.86, green: 0.30, blue: 0.24)
        case .tokyoSlate: return Color(red: 0.02, green: 0.71, blue: 0.83)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.22, green: 0.78, blue: 0.95)
        case .desertTitanium: return Color(red: 0.44, green: 0.53, blue: 0.63)
        case .appleIntelligence: return Color(red: 0.51, green: 0.55, blue: 0.97)
        case .proMonochrome: return Color(red: 0.62, green: 0.66, blue: 0.72)
        case .materialExpressive: return Color(red: 0.12, green: 0.56, blue: 0.24)
        case .geminiAurora: return Color(red: 0.48, green: 0.38, blue: 1.00)
        case .pixelSage: return Color(red: 0.78, green: 0.49, blue: 0.34)
        case .nordicPaper: return Color(red: 0.16, green: 0.36, blue: 0.58)
        case .tokyoSlate: return Color(red: 0.66, green: 0.33, blue: 0.97)
        }
    }

    var surfaceTint: Color {
        accentColor.opacity(0.065)
    }

    var growthColor: Color {
        switch self {
        case .liquidGlass: return Color(red: 1.00, green: 0.58, blue: 0.20)
        case .desertTitanium: return Color(red: 0.84, green: 0.47, blue: 0.25)
        case .appleIntelligence: return Color(red: 0.98, green: 0.44, blue: 0.52)
        case .proMonochrome: return Color(red: 0.88, green: 0.52, blue: 0.24)
        case .materialExpressive: return Color(red: 0.85, green: 0.19, blue: 0.15)
        case .geminiAurora: return Color(red: 0.95, green: 0.43, blue: 0.52)
        case .pixelSage: return Color(red: 0.80, green: 0.42, blue: 0.28)
        case .nordicPaper: return Color(red: 0.86, green: 0.30, blue: 0.24)
        case .tokyoSlate: return Color(red: 0.96, green: 0.62, blue: 0.04)
        }
    }

    var reclaimColor: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.18, green: 0.78, blue: 0.66)
        case .desertTitanium: return Color(red: 0.34, green: 0.68, blue: 0.61)
        case .appleIntelligence: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .proMonochrome: return Color(red: 0.35, green: 0.70, blue: 0.58)
        case .materialExpressive: return Color(red: 0.12, green: 0.56, blue: 0.24)
        case .geminiAurora: return Color(red: 0.14, green: 0.76, blue: 0.88)
        case .pixelSage: return Color(red: 0.24, green: 0.48, blue: 0.39)
        case .nordicPaper: return Color(red: 0.21, green: 0.55, blue: 0.45)
        case .tokyoSlate: return Color(red: 0.06, green: 0.73, blue: 0.51)
        }
    }

    var chartPalette: [Color] {
        switch self {
        case .liquidGlass:
            return [
                Color(red: 0.04, green: 0.52, blue: 1.00),
                Color(red: 0.22, green: 0.78, blue: 0.95),
                Color(red: 0.37, green: 0.36, blue: 0.90),
                Color(red: 0.19, green: 0.82, blue: 0.65),
                Color(red: 0.39, green: 0.82, blue: 1.00),
                Color(red: 0.75, green: 0.35, blue: 0.95),
                Color(red: 1.00, green: 0.62, blue: 0.18),
                Color(red: 1.00, green: 0.42, blue: 0.54)
            ]
        case .desertTitanium:
            return [
                Color(red: 0.77, green: 0.64, blue: 0.49),
                Color(red: 0.58, green: 0.47, blue: 0.36),
                Color(red: 0.44, green: 0.53, blue: 0.63),
                Color(red: 0.34, green: 0.68, blue: 0.61),
                Color(red: 0.84, green: 0.47, blue: 0.25),
                Color(red: 0.66, green: 0.68, blue: 0.72),
                Color(red: 0.49, green: 0.43, blue: 0.56),
                Color(red: 0.82, green: 0.71, blue: 0.56)
            ]
        case .appleIntelligence:
            return [
                Color(red: 0.85, green: 0.27, blue: 0.94),
                Color(red: 0.51, green: 0.55, blue: 0.97),
                Color(red: 0.98, green: 0.44, blue: 0.52),
                Color(red: 0.22, green: 0.74, blue: 0.97),
                Color(red: 0.98, green: 0.57, blue: 0.24),
                Color(red: 0.66, green: 0.33, blue: 0.97),
                Color(red: 0.20, green: 0.83, blue: 0.60),
                Color(red: 0.96, green: 0.45, blue: 0.71)
            ]
        case .proMonochrome:
            return [
                Color(white: 0.32), Color(white: 0.44), Color(white: 0.56),
                Color(red: 0.36, green: 0.43, blue: 0.51),
                Color(red: 0.47, green: 0.52, blue: 0.58),
                Color(white: 0.66),
                Color(red: 0.29, green: 0.37, blue: 0.45),
                Color(white: 0.50)
            ]
        case .materialExpressive:
            return [
                Color(red: 0.10, green: 0.45, blue: 0.91),
                Color(red: 0.12, green: 0.56, blue: 0.24),
                Color(red: 0.98, green: 0.67, blue: 0.00),
                Color(red: 0.85, green: 0.19, blue: 0.15),
                Color(red: 0.58, green: 0.20, blue: 0.92),
                Color(red: 0.01, green: 0.61, blue: 0.90),
                Color(red: 0.00, green: 0.54, blue: 0.48),
                Color(red: 0.90, green: 0.32, blue: 0.55)
            ]
        case .geminiAurora:
            return [
                Color(red: 0.26, green: 0.52, blue: 0.96),
                Color(red: 0.48, green: 0.38, blue: 1.00),
                Color(red: 0.14, green: 0.76, blue: 0.88),
                Color(red: 0.75, green: 0.52, blue: 0.99),
                Color(red: 0.20, green: 0.66, blue: 0.55),
                Color(red: 0.95, green: 0.43, blue: 0.52),
                Color(red: 0.38, green: 0.45, blue: 0.96),
                Color(red: 0.18, green: 0.83, blue: 0.75)
            ]
        case .pixelSage:
            return [
                Color(red: 0.24, green: 0.48, blue: 0.39),
                Color(red: 0.78, green: 0.49, blue: 0.34),
                Color(red: 0.76, green: 0.64, blue: 0.42),
                Color(red: 0.36, green: 0.56, blue: 0.49),
                Color(red: 0.42, green: 0.52, blue: 0.62),
                Color(red: 0.56, green: 0.65, blue: 0.44),
                Color(red: 0.66, green: 0.46, blue: 0.48),
                Color(red: 0.30, green: 0.60, blue: 0.54)
            ]
        case .nordicPaper:
            return [
                Color(red: 0.86, green: 0.30, blue: 0.24),
                Color(red: 0.16, green: 0.36, blue: 0.58),
                Color(red: 0.82, green: 0.58, blue: 0.18),
                Color(red: 0.21, green: 0.55, blue: 0.45),
                Color(red: 0.46, green: 0.38, blue: 0.56),
                Color(red: 0.68, green: 0.42, blue: 0.28),
                Color(red: 0.26, green: 0.52, blue: 0.62),
                Color(red: 0.52, green: 0.55, blue: 0.48)
            ]
        case .tokyoSlate:
            return [
                Color(red: 0.02, green: 0.71, blue: 0.83),
                Color(red: 0.06, green: 0.73, blue: 0.51),
                Color(red: 0.66, green: 0.33, blue: 0.97),
                Color(red: 0.96, green: 0.62, blue: 0.04),
                Color(red: 0.23, green: 0.51, blue: 0.96),
                Color(red: 0.93, green: 0.28, blue: 0.60),
                Color(red: 0.08, green: 0.72, blue: 0.65),
                Color(red: 0.51, green: 0.55, blue: 0.97)
            ]
        }
    }

    var previewSwatches: [Color] {
        Array(chartPalette.prefix(4))
    }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentColor, secondaryAccent],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
