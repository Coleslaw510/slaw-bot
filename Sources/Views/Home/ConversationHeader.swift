import SwiftUI

struct ConversationHeader: View {
    let reachable: Bool
    let host: String
    let balanceTitle: String
    let isBalanceLoading: Bool
    let onBalance: () -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DeepSeekChip(title: balanceTitle, isLoading: isBalanceLoading, action: onBalance)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("SLAW BOT")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(2.4)
                        .foregroundStyle(Theme.accent)
                    Text("Conversations")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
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
