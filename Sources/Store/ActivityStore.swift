import Foundation

/// Latest agent status per conversation, so the home list can say what a run
/// is doing even after the chat screen has published it.
@MainActor
final class ActivityStore: ObservableObject {
    @Published private(set) var entries: [String: AgentActivity] = [:]

    func activity(for conversationId: String) -> AgentActivity? {
        entries[conversationId]
    }

    func line(for conversationId: String) -> String? {
        guard let activity = entries[conversationId], activity.isLive || activity.phase == .error else {
            return nil
        }
        let line = activity.statusLine
        return line.isEmpty ? nil : line
    }

    func record(_ activity: AgentActivity, for conversationId: String) {
        if entries[conversationId] == activity { return }
        entries[conversationId] = activity
    }

    func forget(_ conversationId: String) {
        entries.removeValue(forKey: conversationId)
    }
}
