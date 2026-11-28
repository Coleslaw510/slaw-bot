import SwiftUI
import UIKit

/// Renders the vector avatar once and reuses the bitmap, so scrolling does not
/// re-run gradients, blurs and shadows for every message.
struct AvatarImage: View {
    let seed: String
    var size: CGFloat = 54

    @Environment(\.displayScale) private var displayScale

    private var padding: CGFloat { max(2, size * 0.18) }

    var body: some View {
        if let image = AvatarRenderer.image(seed: seed, size: size, pad: padding, scale: displayScale) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size + padding * 2, height: size + padding * 2)
                .padding(-padding)
                .accessibilityHidden(true)
        } else {
            CartoonAvatar(seed: seed, size: size)
        }
    }
}

@MainActor
enum AvatarRenderer {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(seed: String, size: CGFloat, pad: CGFloat, scale: CGFloat) -> UIImage? {
        let key = "\(seed)|\(Int(size))|\(Int(scale * 100))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let canvas = size + pad * 2
        let renderer = ImageRenderer(
            content: CartoonAvatar(seed: seed, size: size)
                .frame(width: canvas, height: canvas)
        )
        renderer.scale = scale
        guard let image = renderer.uiImage else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
