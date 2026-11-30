import SwiftUI

struct ConversationHeader: View {
    @ObservedObject var unread: UnreadStore
    @ObservedObject var previews: PreviewStore
    let conversations: [Conversation]
    let reachable: Bool
    let host: String
    let balanceTitle: String
    let isBalanceLoading: Bool
    let onBalance: () -> Void
    let deepinfraTitle: String
    let isDeepInfraLoading: Bool
    let onDeepInfra: () -> Void
    let onSettings: () -> Void

    private var unreadCount: Int { unread.unreadCount(in: conversations, previews: previews.entries) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                HStack(spacing: 9) {
                    GlassAvatar(seed: "slawbot-mark", symbol: "sparkles", size: 34)
                    Text("SlawBot")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                HStack(spacing: 8) {
                    DeepSeekChip(
                        title: balanceTitle,
                        isLoading: isBalanceLoading,
                        action: onBalance
                    )
                    DeepInfraChip(
                        title: deepinfraTitle,
                        isLoading: isDeepInfraLoading,
                        action: onDeepInfra
                    )
                }
                IconButton(systemName: "gearshape", action: onSettings)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Conversations")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 7) {
                    StatusDot(status: reachable ? .running : .error, size: 6, pulse: true)
                    Text(reachable ? "Connected" : "Offline")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(reachable ? Theme.textSecondary : Theme.red)
                    Text("·").foregroundStyle(Theme.textTertiary)
                    Text(host)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    if unreadCount > 0 {
                        Text("\(unreadCount) new")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassCapsule()
                    }
                }
            }
        }
    }
}
