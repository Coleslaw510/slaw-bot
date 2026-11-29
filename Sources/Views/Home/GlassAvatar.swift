import SwiftUI

/// A quiet, glassy monogram. No cartoon faces, no colour noise.
struct GlassAvatar: View {
    var seed: String = ""
    var initials: String? = nil
    var symbol: String? = nil
    var size: CGFloat = 44

    private var monogram: String {
        let source = (initials ?? seed).trimmed
        guard let first = source.first else { return "S" }
        return String(first).uppercased()
    }

    private var shades: [Color] {
        let variant = Int(abs(seed.hashValue) % 2)
        if variant == 0 {
            return [
                Color(light: 0xFFFFFF, dark: 0x3C3C43),
                Color(light: 0xE7E7EC, dark: 0x151518)
            ]
        }
        return [
            Color(light: 0xFAFAFC, dark: 0x4A4A52),
            Color(light: 0xDDDDE3, dark: 0x0D0D10)
        ]
    }

    var body: some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)
            Circle().fill(
                LinearGradient(colors: shades, startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            Circle().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.55), .white.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: max(0.75, size * 0.012)
            )

            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.36, weight: .light))
                    .foregroundStyle(Theme.textPrimary)
            } else {
                Text(monogram)
                    .font(.system(size: size * 0.38, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .shadow(color: .black.opacity(0.18), radius: size * 0.12, x: 0, y: size * 0.05)
        .accessibilityHidden(true)
    }
}
