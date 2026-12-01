import Foundation

/// Keeps the newest conversation messages on disk, so reopening a chat shows
/// its history even when the app server returns no events. Entries are plain
/// JSON; only messages are stored, not tool calls or state updates.
enum ChatHistoryStore {
    private static let prefix = "slawbot.history."
    private static let messageLimit = 400
    private static let conversationLimit = 40

    static func load(_ conversationId: String) -> [MessageItem] {
        guard let data = UserDefaults.standard.data(forKey: key(conversationId)),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return entries.map { $0.message }
    }

    static func save(_ messages: [MessageItem], for conversationId: String) {
        let entries = messages
            .filter { !$0.isPending && !$0.isTyping && !$0.text.trimmed.isEmpty }
            .suffix(messageLimit)
            .map(Entry.init)
        guard let data = try? JSONEncoder().encode(Array(entries)) else { return }
        UserDefaults.standard.set(data, forKey: key(conversationId))
        touch(conversationId)
    }

    static func forget(_ conversationId: String) {
        UserDefaults.standard.removeObject(forKey: key(conversationId))
    }

    /// Drops the oldest conversations once the cache grows past the cap, so the
    /// app does not keep every chat forever.
    private static func touch(_ conversationId: String) {
        let defaults = UserDefaults.standard
        var order = defaults.stringArray(forKey: orderKey) ?? []
        order.removeAll { $0 == conversationId }
        order.append(conversationId)
        while order.count > conversationLimit {
            forget(order.removeFirst())
        }
        defaults.set(order, forKey: orderKey)
    }

    private static func key(_ conversationId: String) -> String {
        prefix + conversationId
    }

    private static let orderKey = "slawbot.historyOrder"

    private struct Entry: Codable {
        let id: String
        let role: String
        let text: String
        let timestamp: Date?
        let sequence: Int

        init(_ message: MessageItem) {
            id = message.id
            role = message.role
            text = message.text
            timestamp = message.timestamp
            sequence = message.sequence
        }

        var message: MessageItem {
            MessageItem(
                id: id,
                role: role,
                text: text,
                timestamp: timestamp,
                isPending: false,
                sequence: sequence
            )
        }
    }
}
