import Foundation

/// Tracks which conversations were seen since their last activity, so the home
/// list can show a blue dot like Messages. The first run seeds every existing
/// conversation as read, which avoids a wall of dots on install.
@MainActor
final class UnreadStore: ObservableObject {
    private static let key = "slawbot.lastRead"
    private static let seededKey = "slawbot.lastReadSeededAt"
    private static let limit = 400

    @Published private(set) var lastRead: [String: Date]

    init() {
        lastRead = Self.load()
    }

    func isUnread(_ conversation: Conversation) -> Bool {
        guard conversation.status != .archived else { return false }
        if let seen = lastRead[conversation.id] {
            return conversation.updatedDate > seen
        }
        // A conversation created after the first run counts as new.
        guard let seededAt = Self.seededAt else { return false }
        return (conversation.createdAt ?? conversation.updatedDate) > seededAt
    }

    /// Seeds history once, then marks a conversation read up to its current
    /// activity. Passing the conversation keeps the mark ahead of clock skew.
    func markRead(_ conversation: Conversation) {
        let stamp = max(Date(), conversation.updatedDate)
        if let existing = lastRead[conversation.id], existing >= stamp { return }
        lastRead[conversation.id] = stamp
        persist()
    }

    func markRead(_ conversation: Conversation, at date: Date) {
        let stamp = max(date, conversation.updatedDate)
        guard lastRead[conversation.id] ?? .distantPast < stamp else { return }
        lastRead[conversation.id] = stamp
        persist()
    }

    func seed(_ conversations: [Conversation]) {
        guard Self.seededAt == nil else { return }
        for conversation in conversations {
            lastRead[conversation.id] = conversation.updatedDate
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.seededKey)
        persist()
    }

    func forget(_ conversationId: String) {
        guard lastRead.removeValue(forKey: conversationId) != nil else { return }
        persist()
    }

    private static var seededAt: Date? {
        let value = UserDefaults.standard.double(forKey: seededKey)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    private func persist() {
        if lastRead.count > Self.limit {
            let keep = lastRead.sorted { $0.value > $1.value }.prefix(Self.limit)
            lastRead = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        let encoded = lastRead.mapValues { $0.timeIntervalSince1970 }
        UserDefaults.standard.set(encoded, forKey: Self.key)
    }

    private static func load() -> [String: Date] {
        guard let stored = UserDefaults.standard.dictionary(forKey: key) else { return [:] }
        return stored.compactMapValues { value in
            (value as? Double).map(Date.init(timeIntervalSince1970:))
        }
    }
}
