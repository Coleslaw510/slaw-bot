import SwiftUI
import UIKit

struct MessageBubble: View {
    let message: MessageItem
    let avatarSeed: String
    var bubbleColor: ChatBubbleColor = .ink

    var body: some View {
        if message.isTyping {
            typingBubble
        } else {
            bubble
        }
    }

    private var bubble: some View {
        HStack(alignment: .bottom, spacing: 9) {
            if message.isUser {
                Spacer(minLength: 44)
            } else {
                AvatarImage(seed: avatarSeed, symbol: "sparkles", size: 24)
            }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 5) {
                if !message.thumbnails.isEmpty {
                    thumbnailRow
                }
                Text(MarkdownStore.shared.attributed(for: message.text))
                    .font(.system(size: 15.5))
                    .foregroundStyle(message.isUser ? bubbleColor.text : Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(bubbleBackground)

                HStack(spacing: 4) {
                    if message.isPending {
                        Image(systemName: "clock")
                            .font(.system(size: 8, weight: .bold))
                    }
                    Text(message.timestamp?.chatTimestamp ?? "")
                        .font(.system(size: 9.5, weight: .regular))
                }
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 3)
            }

            if !message.isUser {
                Spacer(minLength: 30)
            }
        }
        .opacity(message.isPending ? 0.65 : 1)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.text
            } label: {
                Label("Copy message", systemImage: "doc.on.doc")
            }
        }
    }

    private var thumbnailRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(message.thumbnails.prefix(3).enumerated()), id: \.offset) { _, data in
                if let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private var typingBubble: some View {
        HStack(alignment: .bottom, spacing: 9) {
            AvatarImage(seed: avatarSeed, symbol: "sparkles", size: 24)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    if message.text.isEmpty {
                        TypingDots()
                    } else {
                        Text(message.text)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Theme.chipFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Theme.stroke, lineWidth: 0.5)
                        )
                )
                .transition(.opacity)
            }
            Spacer(minLength: 30)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message.text.isEmpty ? "Slaw is typing" : message.text)
    }

    private var bubbleBackground: some View {
        Group {
            if message.isUser {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(bubbleColor.fill)
            } else {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Theme.chipFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Theme.stroke, lineWidth: 0.5)
                    )
            }
        }
    }
}

/// Three dots that light in sequence while a reply is on its way.
struct TypingDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.35)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.35)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Theme.textSecondary)
                        .frame(width: 6, height: 6)
                        .opacity(tick % 3 == index ? 1 : 0.3)
                }
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// Parsing markdown on every scroll pass is the main cause of jank in long
/// conversations, so keep a bounded cache of parsed strings.
final class MarkdownStore {
    static let shared = MarkdownStore()

    private var storage: [String: AttributedString] = [:]
    private var order: [String] = []
    private let limit = 240

    func attributed(for text: String) -> AttributedString {
        if let cached = storage[text] { return cached }

        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        let value = (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)

        storage[text] = value
        order.append(text)
        if order.count > limit {
            storage[order.removeFirst()] = nil
        }
        return value
    }
}
