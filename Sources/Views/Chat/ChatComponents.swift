import SwiftUI

struct ChatBanner: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var tint: Color = Theme.amber
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(0.12)))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(tint.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(tint.opacity(0.18), lineWidth: 1)
                )
        )
    }
}

struct ChatHeader: View {
    let conversation: Conversation
    var activityLine: String = ""

    var body: some View {
        HStack(spacing: 9) {
            AvatarImage(seed: conversation.id, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(conversation.displayTitle)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    StatusDot(status: conversation.status, size: 5, pulse: !activityLine.isEmpty)
                    Text(subtitle)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(
                            activityLine.isEmpty
                                ? Theme.statusColor(conversation.status)
                                : Theme.textSecondary
                        )
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: 230, alignment: .leading)
    }

    /// "Running" is the sandbox, not the task. When the agent is idle the
    /// subtitle says Ready so a finished task does not look in progress.
    private var subtitle: String {
        if !activityLine.isEmpty { return activityLine }
        if conversation.status == .running { return "Ready" }
        return conversation.status.label
    }
}
