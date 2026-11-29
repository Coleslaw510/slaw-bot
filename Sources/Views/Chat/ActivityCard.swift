import SwiftUI

/// A short status under the latest message, in the style of "Chipping away".
/// A real plain-English thought wins. Otherwise the line rotates while work
/// is in progress, and the whole row disappears when the task ends.
struct ActivityCard: View {
    let activity: AgentActivity

    var body: some View {
        TimelineView(.periodic(from: .now, by: 4)) { context in
            HStack(spacing: 8) {
                Circle()
                    .fill(activity.phase == .waiting ? Theme.amber : Theme.accent)
                    .frame(width: 7, height: 7)
                Text(line(at: context.date))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.leading, 44)
            .accessibilityLabel(line(at: context.date))
        }
    }

    private func line(at date: Date) -> String {
        if activity.phase == .waiting { return "Waiting for you to confirm" }
        if !PlainStatus.isCanned(activity.headline), !activity.headline.isEmpty {
            return activity.headline
        }
        let choices = bank
        let tick = Int(date.timeIntervalSince1970 / 4)
        return choices[abs(tick) % choices.count]
    }

    private var bank: [String] {
        var lines = ["Chipping away", "Still on it", "Working through this"]
        let specific = activity.headline
        if PlainStatus.isCanned(specific), specific != "Working on it", specific != "Working on your message" {
            lines.insert(specific, at: 0)
        }
        return lines
    }
}
