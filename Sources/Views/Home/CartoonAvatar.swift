import SwiftUI

struct FaceTraits {
    let colors: [Color]
    let eyeStyle: Int
    let mouthStyle: Int
    let accessory: Int
    let pupilShift: CGFloat
    let tilt: Double
    let blush: Bool

    init(seed: String) {
        let hash = Self.hash(seed)
        colors = Self.palettes[Int(hash % UInt64(Self.palettes.count))]
        eyeStyle = Int((hash >> 3) % 4)
        mouthStyle = Int((hash >> 7) % 4)
        accessory = Int((hash >> 11) % 5)
        pupilShift = CGFloat(Int((hash >> 15) % 5) - 2) * 0.018
        tilt = Double(Int((hash >> 19) % 9) - 4)
        blush = (hash >> 23) % 3 != 0
    }

    private static func hash(_ seed: String) -> UInt64 {
        var value: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            value = (value ^ UInt64(byte)) &* 1099511628211
        }
        return value
    }

    private static let palettes: [[Color]] = [
        [Color(hex: 0xFFC078), Color(hex: 0xF97362)],
        [Color(hex: 0x9BD8FF), Color(hex: 0x5B7CFA)],
        [Color(hex: 0x8CF0D3), Color(hex: 0x14B8A6)],
        [Color(hex: 0xFFB4D8), Color(hex: 0xB45CF0)],
        [Color(hex: 0xFFE58A), Color(hex: 0xF59E0B)],
        [Color(hex: 0xC9B8FF), Color(hex: 0x7C5CF0)],
        [Color(hex: 0xA9F0B8), Color(hex: 0x22C55E)],
        [Color(hex: 0xFFB3A7), Color(hex: 0xF04D5E)]
    ]
}

struct CartoonAvatar: View {
    let seed: String
    var size: CGFloat = 54

    private var traits: FaceTraits { FaceTraits(seed: seed) }
    private var ink: Color { Color(hex: 0x2B2035) }

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(
                colors: traits.colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: max(1, size * 0.018))
            Circle()
                .fill(.white.opacity(0.16))
                .frame(width: size * 0.28, height: size * 0.2)
                .blur(radius: size * 0.02)
                .offset(x: -size * 0.2, y: -size * 0.24)

            accessoryView
            eyesView.offset(y: -size * 0.04)
            mouthView.offset(y: size * 0.19)
            if traits.blush { blushView.offset(y: size * 0.13) }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .rotationEffect(.degrees(traits.tilt))
        .shadow(
            color: (traits.colors.last ?? .clear).opacity(0.35),
            radius: size * 0.16,
            x: 0,
            y: size * 0.08
        )
        .accessibilityHidden(true)
    }

    private var eyesView: some View {
        HStack(spacing: size * 0.17) {
            switch traits.eyeStyle {
            case 0:
                normalEye; normalEye
            case 1:
                closedEye; closedEye
            case 2:
                normalEye; closedEye
            default:
                sparkleEye; sparkleEye
            }
        }
    }

    private var normalEye: some View {
        Ellipse()
            .fill(.white)
            .frame(width: size * 0.16, height: size * 0.19)
            .overlay(alignment: .bottom) {
                Circle()
                    .fill(ink)
                    .frame(width: size * 0.075, height: size * 0.075)
                    .offset(x: traits.pupilShift * size, y: -size * 0.026)
            }
    }

    private var closedEye: some View {
        SmileShape()
            .stroke(ink.opacity(0.9), style: StrokeStyle(
                lineWidth: max(1.4, size * 0.022),
                lineCap: .round
            ))
            .frame(width: size * 0.15, height: size * 0.07)
            .rotationEffect(.degrees(180))
    }

    private var sparkleEye: some View {
        Ellipse()
            .fill(.white)
            .frame(width: size * 0.19, height: size * 0.22)
            .overlay(alignment: .bottom) {
                ZStack {
                    Circle().fill(ink).frame(width: size * 0.09, height: size * 0.09)
                    Circle().fill(.white.opacity(0.9))
                        .frame(width: size * 0.028, height: size * 0.028)
                        .offset(x: -size * 0.02, y: -size * 0.025)
                }
                .offset(y: -size * 0.03)
            }
    }

    @ViewBuilder
    private var mouthView: some View {
        switch traits.mouthStyle {
        case 0:
            SmileShape()
                .stroke(ink.opacity(0.88), style: StrokeStyle(
                    lineWidth: max(1.4, size * 0.022),
                    lineCap: .round
                ))
                .frame(width: size * 0.2, height: size * 0.09)
        case 1:
            Ellipse()
                .fill(ink.opacity(0.9))
                .frame(width: size * 0.15, height: size * 0.11)
                .overlay(alignment: .bottom) {
                    Ellipse()
                        .fill(Color(hex: 0xFF8FA3))
                        .frame(width: size * 0.07, height: size * 0.04)
                        .offset(y: -size * 0.012)
                }
        case 2:
            Circle()
                .fill(ink.opacity(0.9))
                .frame(width: size * 0.075, height: size * 0.075)
        default:
            HStack(spacing: size * 0.01) {
                SmileShape().stroke(ink.opacity(0.88), lineWidth: max(1.2, size * 0.018))
                    .frame(width: size * 0.08, height: size * 0.05)
                SmileShape().stroke(ink.opacity(0.88), lineWidth: max(1.2, size * 0.018))
                    .frame(width: size * 0.08, height: size * 0.05)
            }
        }
    }

    private var blushView: some View {
        HStack(spacing: size * 0.36) {
            Circle().fill(.white.opacity(0.35)).frame(width: size * 0.09, height: size * 0.06)
            Circle().fill(.white.opacity(0.35)).frame(width: size * 0.09, height: size * 0.06)
        }
    }

    @ViewBuilder
    private var accessoryView: some View {
        switch traits.accessory {
        case 1:
            VStack(spacing: 0) {
                Circle().fill(ink.opacity(0.85)).frame(width: size * 0.075, height: size * 0.075)
                Capsule().fill(ink.opacity(0.65)).frame(width: size * 0.022, height: size * 0.14)
            }
            .offset(y: -size * 0.5)
        case 2:
            HStack(spacing: size * 0.26) {
                Triangle().fill(.white.opacity(0.75)).frame(width: size * 0.1, height: size * 0.11)
                Triangle().fill(.white.opacity(0.75)).frame(width: size * 0.1, height: size * 0.11)
            }
            .offset(y: -size * 0.45)
        case 3:
            HStack(spacing: size * 0.02) {
                Ellipse().fill(Color(hex: 0x3FA86B)).frame(width: size * 0.14, height: size * 0.08)
                    .rotationEffect(.degrees(-35))
                Ellipse().fill(Color(hex: 0x58C47F)).frame(width: size * 0.14, height: size * 0.08)
                    .rotationEffect(.degrees(35))
            }
            .offset(y: -size * 0.48)
        case 4:
            ZStack {
                Circle()
                    .trim(from: 0.54, to: 0.96)
                    .stroke(ink.opacity(0.7), style: StrokeStyle(lineWidth: size * 0.028, lineCap: .round))
                    .frame(width: size * 0.94, height: size * 0.94)
                HStack(spacing: size * 0.72) {
                    Capsule().fill(ink.opacity(0.8)).frame(width: size * 0.08, height: size * 0.14)
                    Capsule().fill(ink.opacity(0.8)).frame(width: size * 0.08, height: size * 0.14)
                }
            }
            .offset(y: size * 0.02)
        default:
            EmptyView()
        }
    }
}

struct SmileShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
