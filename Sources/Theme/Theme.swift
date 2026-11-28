import SwiftUI
import UIKit

enum Theme {
    static let backgroundTop = Color(light: 0xF5F7FC, dark: 0x0A0E13)
    static let backgroundBottom = Color(light: 0xE9EEF7, dark: 0x111923)

    static let surface = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.045)
    static let surfaceRaised = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.075)
    static let stroke = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.08)
    static let strokeStrong = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.16, darkAlpha: 0.14)

    static let fieldFill = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.06)
    static let chipFill = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.055)
    static let iconFill = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.07)
    static let trackFill = Color(light: 0x0B1220, dark: 0xFFFFFF, lightAlpha: 0.035, darkAlpha: 0.035)

    static let textPrimary = Color(light: 0x11161F, dark: 0xF7F9FC)
    static let textSecondary = Color(light: 0x58606E, dark: 0x94A1B2)
    static let textTertiary = Color(light: 0x8A93A3, dark: 0x66717F)

    static let accent = Color(light: 0x5A6CE8, dark: 0x8B9DFF)
    static let accentWarm = Color(light: 0x8B5CF6, dark: 0xB79CFF)
    static let green = Color(light: 0x16A34A, dark: 0x4ADE80)
    static let amber = Color(light: 0xB45309, dark: 0xFBBF24)
    static let red = Color(light: 0xE11D48, dark: 0xFB7185)
    static let blue = Color(light: 0x2563EB, dark: 0x60A5FA)
    static let teal = Color(light: 0x0D9488, dark: 0x5EEAD4)

    static let userGradient = LinearGradient(
        colors: [Color(hex: 0x6675F5), Color(hex: 0x9A6BFF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static var background: some View {
        ZStack {
            LinearGradient(
                colors: [backgroundTop, backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [accent.opacity(0.16), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 420
            )
            RadialGradient(
                colors: [teal.opacity(0.07), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
    }

    static func statusColor(_ status: RuntimeStatus) -> Color {
        switch status {
        case .running: return green
        case .paused: return amber
        case .starting: return blue
        case .stopping: return textSecondary
        case .error: return red
        case .archived: return textTertiary
        case .unknown: return textSecondary
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: CGFloat(alpha)
        )
    }
}

struct CardBackground: ViewModifier {
    var radius: CGFloat = 24
    var raised: Bool = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(raised ? Theme.surfaceRaised : Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func card(radius: CGFloat = 24, raised: Bool = false) -> some View {
        modifier(CardBackground(radius: radius, raised: raised))
    }

    func screenPadding() -> some View {
        padding(.horizontal, 20)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

extension Date {
    var chatTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: self)
    }

    var relativeShort: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
