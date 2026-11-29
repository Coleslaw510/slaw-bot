import Foundation

extension AppStore {
    /// Kept so older call sites still compile. Refresh now reconciles through
    /// persisted snapshots inside `publish`.
    func recordActivity(in items: [Conversation]) {
        unread.reconcile(items, previews: previews.entries, openChatId: openChatId)
    }
}
