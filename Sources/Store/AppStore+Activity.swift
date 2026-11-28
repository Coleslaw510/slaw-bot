import Foundation

extension AppStore {
    /// A conversation whose state changed while the user was elsewhere gets a
    /// blue dot on the home list.
    func recordActivity(in items: [Conversation]) {
        let previous = Dictionary(uniqueKeysWithValues: conversations.map {
            ($0.id, $0.executionStatus)
        })
        guard !previous.isEmpty else { return }
        for item in items where item.executionStatus != (previous[item.id] ?? nil) {
            guard item.id != openChatId, item.status != .archived else { continue }
            unread.markActivity(item.id)
        }
    }
}
