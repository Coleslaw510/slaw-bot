import SwiftUI
import UIKit

/// Renders the glass avatar once and reuses the bitmap, so scrolling does not
/// re-run material, gradient and shadow work for every message.
struct AvatarImage: View {
    let seed: String
    var initials: String? = nil
    var symbol: String? = nil
    var size: CGFloat = 44

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme

    private var padding: CGFloat { max(2, size * 0.18) }

    var body: some View {
        if let image = AvatarRenderer.image(
            seed: seed,
            initials: initials,
            symbol: symbol,
            size: size,
            pad: padding,
            scale: displayScale,
            scheme: colorScheme
        ) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size + padding * 2, height: size + padding * 2)
                .padding(-padding)
                .accessibilityHidden(true)
        } else {
            GlassAvatar(seed: seed, initials: initials, symbol: symbol, size: size)
        }
    }
}

@MainActor
enum AvatarRenderer {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(
        seed: String,
        initials: String?,
        symbol: String?,
        size: CGFloat,
        pad: CGFloat,
        scale: CGFloat,
        scheme: ColorScheme
    ) -> UIImage? {
        let dark = scheme == .dark
        let key = "\(seed)|\(initials ?? "")|\(symbol ?? "")|\(Int(size))|\(Int(scale * 100))|\(dark)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let canvas = size + pad * 2
        let renderer = ImageRenderer(
            content: GlassAvatar(seed: seed, initials: initials, symbol: symbol, size: size)
                .environment(\.colorScheme, scheme)
                .frame(width: canvas, height: canvas)
        )
        renderer.scale = scale
        guard let image = renderer.uiImage else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
