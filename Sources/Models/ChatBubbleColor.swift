import SwiftUI

/// Colors for the user's message bubble. The default stays the monochrome ink
/// used everywhere else; the rest are quiet, tinted glass that still reads in
/// both light and dark mode.
enum ChatBubbleColor: String, CaseIterable, Identifiable {
    case ink
    case ocean
    case forest
    case plum
    case rose
    case sunset
    case slate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ink: return "Ink"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .plum: return "Plum"
        case .rose: return "Rose"
        case .sunset: return "Sunset"
        case .slate: return "Slate"
        }
    }

    /// Fill for a user message bubble.
    var fill: Color {
        switch self {
        case .ink: return Theme.accent
        case .ocean: return Color(light: 0x1069E0, dark: 0x2C7BEF)
        case .forest: return Color(light: 0x1B7F51, dark: 0x2E9C6A)
        case .plum: return Color(light: 0x6A3BB5, dark: 0x8055CC)
        case .rose: return Color(light: 0xB03A63, dark: 0xC25479)
        case .sunset: return Color(light: 0xB25A18, dark: 0xC97432)
        case .slate: return Color(light: 0x3D414B, dark: 0x4A505C)
        }
    }

    /// Text drawn on `fill`. Fixed so it does not follow the theme.
    var text: Color {
        self == .ink ? Theme.backgroundTop : .white
    }
}
