import SwiftUI

enum Theme {
    static let backgroundTop = Color(hex: 0x0A0E13)
    static let backgroundBottom = Color(hex: 0x111923)
    static let surface = Color.white.opacity(0.045)
    static let surfaceRaised = Color.white.opacity(0.075)
    static let stroke = Color.white.opacity(0.08)
    static let strokeStrong = Color.white.opacity(0.14)
    static let textPrimary = Color(hex: 0xF7F9FC)
    static let textSecondary = Color(hex: 0x94A1B2)
    static let textTertiary = Color(hex: 0x66717F)
    static let accent = Color(hex: 0x8B9DFF)
    static let accentWarm = Color(hex: 0xB79CFF)
    static let green = Color(hex: 0x4ADE80)
    static let amber = Color(hex: 0xFBBF24)
    static let red = Color(hex: 0xFB7185)
    static let blue = Color(hex: 0x60A5FA)
    static let teal = Color(hex: 0x5EEAD4)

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
