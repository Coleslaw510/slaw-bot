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
    let onSettings: () -> Void

    private var unreadCount: Int { unread.unreadCount(in: conversations, previews: previews.entries) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DeepSeekChip(title: balanceTitle, isLoading: isBalanceLoading, action: onBalance)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("SLAW BOT")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(2.4)
                        .foregroundStyle(Theme.accent)
                    HStack(spacing: 8) {
                        Text("Conversations")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        if unreadCount > 0 {
                            Text("\(unreadCount) new")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Theme.blue))
                        }
                    }
                    HStack(spacing: 7) {
                        StatusDot(status: reachable ? .running : .error, size: 7, pulse: true)
                        Text(reachable ? "Connected" : "Offline")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(reachable ? Theme.green : Theme.red)
                        Text("·").foregroundStyle(Theme.textTertiary)
                        Text(host)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                IconButton(systemName: "gearshape.fill", action: onSettings)
            }
        }
    }
}
