import SwiftUI

struct MessageBubble: View {
    let message: MessageItem
    let avatarSeed: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 9) {
            if message.isUser {
                Spacer(minLength: 44)
            } else {
                CartoonAvatar(seed: avatarSeed, size: 26)
            }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 5) {
                Text(attributed)
                    .font(.system(size: 15.5))
                    .foregroundStyle(message.isUser ? Color.white : Theme.textPrimary)
                    .textSelection(.enabled)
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
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                }
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 3)
            }

            if !message.isUser {
                Spacer(minLength: 30)
            }
        }
        .opacity(message.isPending ? 0.65 : 1)
    }

    private var bubbleBackground: some View {
        Group {
            if message.isUser {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.userGradient)
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            }
        }
    }

    private var attributed: AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        return (try? AttributedString(markdown: message.text, options: options))
            ?? AttributedString(message.text)
    }
}
