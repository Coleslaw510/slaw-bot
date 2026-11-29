import SwiftUI
import UIKit

/// Monochrome, glass-first palette. One ink accent, quiet grays, and colour
/// reserved for status only.
enum Theme {
    static let backgroundTop = Color(light: 0xF6F6F8, dark: 0x000000)
    static let backgroundBottom = Color(light: 0xECECF0, dark: 0x0A0A0C)

    static let surface = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.55, darkAlpha: 0.05)
    static let surfaceRaised = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.08)
    static let stroke = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.12)
    static let strokeStrong = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.16, darkAlpha: 0.22)

    static let fieldFill = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.06)
    static let chipFill = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.07)
    static let iconFill = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.08)
    static let trackFill = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.035, darkAlpha: 0.05)

    static let textPrimary = Color(light: 0x0A0A0C, dark: 0xF7F7FA)
    static let textSecondary = Color(light: 0x5C5C64, dark: 0x9B9BA4)
    static let textTertiary = Color(light: 0x8C8C94, dark: 0x65656D)

    /// The only accent: ink. White on dark glass, black on light glass.
    static let accent = Color(light: 0x0A0A0C, dark: 0xFFFFFF)
    static let accentWarm = Color(light: 0x46464E, dark: 0xD5D5DC)

    static let green = Color(light: 0x1C9C53, dark: 0x37D27C)
    static let amber = Color(light: 0xA96A00, dark: 0xF5B54A)
    static let red = Color(light: 0xD32F43, dark: 0xFF6B7A)
    static let blue = Color(light: 0x0A6CFF, dark: 0x6BA8FF)
    static let teal = Color(light: 0x0F8F86, dark: 0x5FDFD4)

    static var background: some View {
        ZStack {
            LinearGradient(
                colors: [backgroundTop, backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.white.opacity(0.06), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [Color.white.opacity(0.03), .clear],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 480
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

/// Frosted glass with a specular edge, close to Apple's Liquid Glass surfaces.
struct GlassBackground: ViewModifier {
    var radius: CGFloat = 24
    var raised: Bool = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(raised ? Theme.surfaceRaised : Theme.surface)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.34), .white.opacity(0.04)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.14), radius: 22, x: 0, y: 12)
    }
}

extension View {
    func card(radius: CGFloat = 24, raised: Bool = false) -> some View {
        modifier(GlassBackground(radius: radius, raised: raised))
    }

    func glassCapsule() -> some View {
        background {
            Capsule()
                .fill(.ultraThinMaterial)
            Capsule()
                .fill(Theme.chipFill)
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.30), .white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }

    func glassField(radius: CGFloat = 18) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.fieldFill)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 0.5)
        }
    }

    func glassRounded(_ radius: CGFloat) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.chipFill)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.28), .white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }

    func screenPadding() -> some View {
        padding(.horizontal, 20)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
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
