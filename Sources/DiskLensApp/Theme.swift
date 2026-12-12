import SwiftUI
import AppKit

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
    case light = "Light & Editorial"
    case dark = "Dark & Expressive"

    var id: String { rawValue }
}

enum AppTheme: String, CaseIterable, Identifiable {
    // Light & Editorial
    case kyotoMoss = "Kyoto Moss & Warm Stone"
    case googleEditorial = "Google Editorial"

    // Dark & Expressive
    case swissTrueBlack = "Swiss True-Black & Signal Vermilion"
    case cosmicOrange = "Cosmic Orange"
    case oceanCobalt = "Ocean Cobalt"
    case doomsday = "Doomsday"
    case slate = "Slate"

    var id: String { rawValue }

    init(persistedRawValue: String) {
        if let exact = AppTheme(rawValue: persistedRawValue) {
            self = exact
            return
        }
        switch persistedRawValue {
        case "Nordic Paper", "Pixel Sage", "Emerald APFS":
            self = .kyotoMoss
        case "Material 3 Expressive", "Liquid Glass", "Strata":
            self = .googleEditorial
        case "Desert Titanium", "Amber Signal":
            self = .cosmicOrange
        case "Gemini Aurora", "Indigo Studio":
            self = .oceanCobalt
        case "Apple Intelligence":
            self = .swissTrueBlack
        case "Pro Monochrome", "Tokyo Slate", "Graphite":
            self = .slate
        default:
            self = .kyotoMoss
        }
    }

    var family: ThemeFamily {
        switch self {
        case .kyotoMoss, .googleEditorial:
            return .light
        case .swissTrueBlack, .cosmicOrange, .oceanCobalt, .doomsday, .slate:
            return .dark
        }
    }

    var shortName: String {
        switch self {
        case .kyotoMoss: return "Kyoto Moss"
        case .googleEditorial: return "Google Editorial"
        case .swissTrueBlack: return "Swiss Vermilion"
        case .cosmicOrange: return "Cosmic Orange"
        case .oceanCobalt: return "Ocean Cobalt"
        case .doomsday: return "Doomsday"
        case .slate: return "Slate"
        }
    }

    var subtitle: String {
        switch self {
        case .kyotoMoss: return "Warm stone & forest moss"
        case .googleEditorial: return "Gallery white & Google Blue"
        case .swissTrueBlack: return "True black & signal vermilion"
        case .cosmicOrange: return "Deep obsidian & cosmic orange"
        case .oceanCobalt: return "Pelagic navy & electric cobalt"
        case .doomsday: return "Armored obsidian & Doom emerald"
        case .slate: return "Architectural matte slate"
        }
    }

    var defaultColorScheme: ColorScheme {
        switch self {
        case .kyotoMoss, .googleEditorial:
            return .light
        case .swissTrueBlack, .cosmicOrange, .oceanCobalt, .doomsday, .slate:
            return .dark
        }
    }

    var canvasBackground: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0xF4 / 255.0, green: 0xF3 / 255.0, blue: 0xEF / 255.0)
        case .googleEditorial: return Color(red: 0xF8 / 255.0, green: 0xF9 / 255.0, blue: 0xFA / 255.0)
        case .swissTrueBlack: return Color(red: 0x05 / 255.0, green: 0x05 / 255.0, blue: 0x06 / 255.0)
        case .cosmicOrange: return Color(red: 0x0C / 255.0, green: 0x0A / 255.0, blue: 0x09 / 255.0)
        case .oceanCobalt: return Color(red: 0x06 / 255.0, green: 0x10 / 255.0, blue: 0x21 / 255.0)
        case .doomsday: return Color(red: 0x07 / 255.0, green: 0x0B / 255.0, blue: 0x09 / 255.0)
        case .slate: return Color(red: 0x14 / 255.0, green: 0x17 / 255.0, blue: 0x1D / 255.0)
        }
    }

    var sidebarBackground: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0xE9 / 255.0, green: 0xE6 / 255.0, blue: 0xDE / 255.0)
        case .googleEditorial: return Color(red: 0xEE / 255.0, green: 0xF1 / 255.0, blue: 0xF5 / 255.0)
        case .swissTrueBlack: return Color(red: 0x1A / 255.0, green: 0x1A / 255.0, blue: 0x1F / 255.0)
        case .cosmicOrange: return Color(red: 0x24 / 255.0, green: 0x1F / 255.0, blue: 0x1C / 255.0)
        case .oceanCobalt: return Color(red: 0x13 / 255.0, green: 0x28 / 255.0, blue: 0x4D / 255.0)
        case .doomsday: return Color(red: 0x16 / 255.0, green: 0x22 / 255.0, blue: 0x1C / 255.0)
        case .slate: return Color(red: 0x26 / 255.0, green: 0x2D / 255.0, blue: 0x39 / 255.0)
        }
    }

    var surfaceBackground: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0xFC / 255.0, green: 0xFB / 255.0, blue: 0xF8 / 255.0)
        case .googleEditorial: return Color(red: 0xFF / 255.0, green: 0xFF / 255.0, blue: 0xFF / 255.0)
        case .swissTrueBlack: return Color(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x14 / 255.0)
        case .cosmicOrange: return Color(red: 0x17 / 255.0, green: 0x14 / 255.0, blue: 0x12 / 255.0)
        case .oceanCobalt: return Color(red: 0x0C / 255.0, green: 0x1B / 255.0, blue: 0x36 / 255.0)
        case .doomsday: return Color(red: 0x0E / 255.0, green: 0x16 / 255.0, blue: 0x12 / 255.0)
        case .slate: return Color(red: 0x1D / 255.0, green: 0x22 / 255.0, blue: 0x2B / 255.0)
        }
    }

    var borderColor: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0x1B / 255.0, green: 0x22 / 255.0, blue: 0x1E / 255.0).opacity(0.11)
        case .googleEditorial: return Color(red: 0x1F / 255.0, green: 0x1F / 255.0, blue: 0x1F / 255.0).opacity(0.10)
        case .swissTrueBlack: return Color.white.opacity(0.12)
        case .cosmicOrange: return Color(red: 1.0, green: 0x8C / 255.0, blue: 0x42 / 255.0).opacity(0.16)
        case .oceanCobalt: return Color(red: 0x3B / 255.0, green: 0x82 / 255.0, blue: 0xF6 / 255.0).opacity(0.18)
        case .doomsday: return Color(red: 0x10 / 255.0, green: 0xB9 / 255.0, blue: 0x81 / 255.0).opacity(0.18)
        case .slate: return Color(red: 0xE2 / 255.0, green: 0xE8 / 255.0, blue: 0xF0 / 255.0).opacity(0.13)
        }
    }

    var accentColor: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0x1B / 255.0, green: 0x5E / 255.0, blue: 0x4B / 255.0)
        case .googleEditorial: return Color(red: 0x1A / 255.0, green: 0x73 / 255.0, blue: 0xE8 / 255.0)
        case .swissTrueBlack: return Color(red: 0xFF / 255.0, green: 0x3B / 255.0, blue: 0x30 / 255.0)
        case .cosmicOrange: return Color(red: 0xFF / 255.0, green: 0x6B / 255.0, blue: 0x1A / 255.0)
        case .oceanCobalt: return Color(red: 0x2F / 255.0, green: 0x6B / 255.0, blue: 0xFF / 255.0)
        case .doomsday: return Color(red: 0x00 / 255.0, green: 0xD2 / 255.0, blue: 0x6A / 255.0)
        case .slate: return Color(red: 0x94 / 255.0, green: 0xA3 / 255.0, blue: 0xB8 / 255.0)
        }
    }

    var accentInkColor: Color {
        switch self {
        case .doomsday:
            return Color(red: 0.02, green: 0.08, blue: 0.05)
        case .slate:
            return Color(red: 0.04, green: 0.07, blue: 0.13)
        case .kyotoMoss, .googleEditorial, .swissTrueBlack, .cosmicOrange, .oceanCobalt:
            return .white
        }
    }

    var reclaimInkColor: Color {
        switch self {
        case .kyotoMoss, .googleEditorial:
            return .white
        case .swissTrueBlack, .cosmicOrange, .oceanCobalt, .doomsday, .slate:
            return Color(red: 0.02, green: 0.08, blue: 0.05)
        }
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: defaultColorScheme == .dark ? .darkAqua : .aqua)
    }

    var nsCanvasColor: NSColor {
        switch self {
        case .kyotoMoss: return NSColor(srgbRed: 0xF4 / 255.0, green: 0xF3 / 255.0, blue: 0xEF / 255.0, alpha: 1.0)
        case .googleEditorial: return NSColor(srgbRed: 0xF8 / 255.0, green: 0xF9 / 255.0, blue: 0xFA / 255.0, alpha: 1.0)
        case .swissTrueBlack: return NSColor(srgbRed: 0x05 / 255.0, green: 0x05 / 255.0, blue: 0x06 / 255.0, alpha: 1.0)
        case .cosmicOrange: return NSColor(srgbRed: 0x0C / 255.0, green: 0x0A / 255.0, blue: 0x09 / 255.0, alpha: 1.0)
        case .oceanCobalt: return NSColor(srgbRed: 0x06 / 255.0, green: 0x10 / 255.0, blue: 0x21 / 255.0, alpha: 1.0)
        case .doomsday: return NSColor(srgbRed: 0x07 / 255.0, green: 0x0B / 255.0, blue: 0x09 / 255.0, alpha: 1.0)
        case .slate: return NSColor(srgbRed: 0x14 / 255.0, green: 0x17 / 255.0, blue: 0x1D / 255.0, alpha: 1.0)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0.24, green: 0.52, blue: 0.42)
        case .googleEditorial: return Color(red: 0.09, green: 0.50, blue: 0.22)
        case .swissTrueBlack: return Color(red: 1.00, green: 0.62, blue: 0.04)
        case .cosmicOrange: return Color(red: 0.98, green: 0.75, blue: 0.14)
        case .oceanCobalt: return Color(red: 0.18, green: 0.83, blue: 0.75)
        case .doomsday: return Color(red: 0.13, green: 0.77, blue: 0.37)
        case .slate: return Color(red: 0.49, green: 0.59, blue: 0.73)
        }
    }

    var surfaceTint: Color {
        accentColor.opacity(0.08)
    }

    var growthColor: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0.85, green: 0.42, blue: 0.26)
        case .googleEditorial: return Color(red: 0.89, green: 0.45, blue: 0.00)
        case .swissTrueBlack: return Color(red: 1.00, green: 0.62, blue: 0.04)
        case .cosmicOrange: return Color(red: 0.98, green: 0.75, blue: 0.14)
        case .oceanCobalt: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .doomsday: return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .slate: return Color(red: 0.98, green: 0.75, blue: 0.14)
        }
    }

    var reclaimColor: Color {
        switch self {
        case .kyotoMoss: return Color(red: 0.18, green: 0.49, blue: 0.39)
        case .googleEditorial: return Color(red: 0.09, green: 0.50, blue: 0.22)
        case .swissTrueBlack: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .cosmicOrange: return Color(red: 0.20, green: 0.83, blue: 0.60)
        case .oceanCobalt: return Color(red: 0.18, green: 0.83, blue: 0.75)
        case .doomsday: return Color(red: 0.13, green: 0.77, blue: 0.37)
        case .slate: return Color(red: 0.29, green: 0.87, blue: 0.50)
        }
    }

    var chartPalette: [Color] {
        switch self {
        case .kyotoMoss:
            return [
                Color(red: 0.11, green: 0.37, blue: 0.29),
                Color(red: 0.24, green: 0.52, blue: 0.42),
                Color(red: 0.72, green: 0.48, blue: 0.32),
                Color(red: 0.85, green: 0.42, blue: 0.26),
                Color(red: 0.36, green: 0.47, blue: 0.56),
                Color(red: 0.58, green: 0.64, blue: 0.46),
                Color(red: 0.76, green: 0.63, blue: 0.42),
                Color(red: 0.45, green: 0.40, blue: 0.48)
            ]
        case .googleEditorial:
            return [
                Color(red: 0.10, green: 0.45, blue: 0.91),
                Color(red: 0.09, green: 0.50, blue: 0.22),
                Color(red: 0.89, green: 0.45, blue: 0.00),
                Color(red: 0.85, green: 0.19, blue: 0.15),
                Color(red: 0.51, green: 0.24, blue: 0.88),
                Color(red: 0.01, green: 0.56, blue: 0.82),
                Color(red: 0.00, green: 0.52, blue: 0.46),
                Color(red: 0.82, green: 0.28, blue: 0.51)
            ]
        case .swissTrueBlack:
            return [
                Color(red: 1.00, green: 0.23, blue: 0.19),
                Color(red: 0.19, green: 0.82, blue: 0.35),
                Color(red: 1.00, green: 0.62, blue: 0.04),
                Color(red: 0.04, green: 0.52, blue: 1.00),
                Color(red: 0.39, green: 0.82, blue: 1.00),
                Color(red: 0.75, green: 0.35, blue: 0.95),
                Color(white: 0.72),
                Color(red: 1.00, green: 0.22, blue: 0.37)
            ]
        case .cosmicOrange:
            return [
                Color(red: 1.00, green: 0.42, blue: 0.10),
                Color(red: 0.98, green: 0.75, blue: 0.14),
                Color(red: 0.20, green: 0.83, blue: 0.60),
                Color(red: 0.96, green: 0.45, blue: 0.71),
                Color(red: 0.38, green: 0.65, blue: 0.98),
                Color(red: 0.98, green: 0.57, blue: 0.24),
                Color(red: 0.66, green: 0.33, blue: 0.97),
                Color(red: 0.78, green: 0.68, blue: 0.58)
            ]
        case .oceanCobalt:
            return [
                Color(red: 0.18, green: 0.42, blue: 1.00),
                Color(red: 0.18, green: 0.83, blue: 0.75),
                Color(red: 0.38, green: 0.65, blue: 0.98),
                Color(red: 0.96, green: 0.62, blue: 0.04),
                Color(red: 0.51, green: 0.55, blue: 0.97),
                Color(red: 0.02, green: 0.71, blue: 0.83),
                Color(red: 0.75, green: 0.52, blue: 0.99),
                Color(red: 0.56, green: 0.66, blue: 0.83)
            ]
        case .doomsday:
            return [
                Color(red: 0.00, green: 0.82, blue: 0.42),
                Color(red: 0.13, green: 0.77, blue: 0.37),
                Color(red: 0.06, green: 0.73, blue: 0.51),
                Color(red: 0.94, green: 0.27, blue: 0.27),
                Color(red: 0.98, green: 0.75, blue: 0.14),
                Color(red: 0.22, green: 0.74, blue: 0.97),
                Color(red: 0.52, green: 0.62, blue: 0.56),
                Color(red: 0.64, green: 0.90, blue: 0.21)
            ]
        case .slate:
            return [
                Color(red: 0.58, green: 0.64, blue: 0.72),
                Color(red: 0.29, green: 0.87, blue: 0.50),
                Color(red: 0.38, green: 0.65, blue: 0.98),
                Color(red: 0.98, green: 0.75, blue: 0.14),
                Color(red: 0.79, green: 0.84, blue: 0.88),
                Color(red: 0.49, green: 0.59, blue: 0.73),
                Color(red: 0.66, green: 0.55, blue: 0.98),
                Color(red: 0.40, green: 0.46, blue: 0.54)
            ]
        }
    }

    var previewSwatches: [Color] {
        [canvasBackground, surfaceBackground, accentColor, reclaimColor]
    }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentColor, secondaryAccent],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
