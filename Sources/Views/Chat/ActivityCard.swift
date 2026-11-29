import SwiftUI

/// Live status under the transcript: the plan, what the agent said it would
/// do, the action in progress, and how long it has been since the last event.
struct ActivityCard: View {
    let activity: AgentActivity
    let signal: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            card(age: age(at: context.date))
        }
    }

    private func card(age: TimeInterval) -> some View {
        let stalled = activity.isLive && activity.phase != .waiting && age > 25
        let tint = stalled ? Theme.amber : (activity.phase == .error ? Theme.red : Theme.accent)
        return VStack(alignment: .leading, spacing: 8) {
            header(age: age, stalled: stalled, tint: tint)
            if !activity.thought.isEmpty && activity.thought != activity.headline {
                Text(activity.thought)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !activity.detail.isEmpty {
                Text(activity.detail)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(3)
            }
            if !activity.steps.isEmpty {
                steps
            }
            if stalled {
                Text(stallCopy(age: age))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(tint.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(tint.opacity(0.2), lineWidth: 1)
                )
        )
        .padding(.leading, 36)
    }

    private func header(age: TimeInterval, stalled: Bool, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(stalled: stalled))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(title(stalled: stalled))
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 6)
            Text(freshness(age: age, stalled: stalled))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(stalled ? Theme.amber : Theme.textTertiary)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(activity.steps.prefix(6))) { step in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: step.isDone ? "checkmark.circle.fill" : (step.isCurrent ? "circle.inset.filled" : "circle"))
                        .font(.system(size: 11))
                        .foregroundStyle(step.isCurrent ? Theme.accent : (step.isDone ? Theme.green : Theme.textTertiary))
                    Text(step.title)
                        .font(.system(size: 12, weight: step.isCurrent ? .semibold : .regular))
                        .foregroundStyle(step.isDone ? Theme.textTertiary : Theme.textPrimary)
                        .strikethrough(step.isDone)
                        .lineLimit(2)
                }
            }
            if activity.steps.count > 6 {
                Text("+\(activity.steps.count - 6) more")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func icon(stalled: Bool) -> String {
        if stalled { return "exclamationmark.arrow.triangle.2.circlepath" }
        switch activity.phase {
        case .planning: return "sparkles"
        case .working: return "bolt.fill"
        case .waiting: return "hand.raised.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .idle: return "circle"
        }
    }

    private func title(stalled: Bool) -> String {
        if stalled { return activity.statusLine.isEmpty ? "May be stuck" : activity.statusLine }
        switch activity.phase {
        case .planning:
            return activity.headline.isEmpty ? "Planning the next step" : activity.headline
        case .working, .waiting, .error:
            return activity.headline.isEmpty ? activity.statusLine : activity.headline
        case .idle:
            return ""
        }
    }

    private func freshness(age: TimeInterval, stalled: Bool) -> String {
        if activity.phase == .error { return "Error" }
        if age < 8 { return "Live" }
        if age < 60 { return "\(Int(age))s" }
        return "\(Int(age / 60))m"
    }

    private func stallCopy(age: TimeInterval) -> String {
        let waited = age < 60 ? "\(Int(age))s" : "\(Int(age / 60))m"
        if age > 90 {
            return "No update for \(waited). The run may be frozen. Pull to refresh, or send a follow-up."
        }
        return "No update for \(waited). Still marked running."
    }

    private func age(at date: Date) -> TimeInterval {
        let stamp = max(activity.updatedAt, signal)
        guard stamp > .distantPast else { return 0 }
        return max(0, date.timeIntervalSince(stamp))
    }
}
