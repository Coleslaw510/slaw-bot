import SwiftUI

/// One plain-English line for the step that is actually in progress.
/// It is removed once that step finishes or the run goes quiet.
struct ActivityCard: View {
    let activity: AgentActivity

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(activity.phase == .waiting ? Theme.amber : Theme.accent)
            Text(activity.statusLine)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.accent.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.accent.opacity(0.18), lineWidth: 1)
                )
        )
        .padding(.leading, 36)
        .accessibilityLabel(activity.statusLine)
    }

    private var icon: String {
        switch activity.phase {
        case .waiting: return "hand.raised.fill"
        case .planning: return "sparkles"
        default: return "bolt.fill"
        }
    }
}
