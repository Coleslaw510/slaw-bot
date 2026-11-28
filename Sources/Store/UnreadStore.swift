import Foundation

/// Tracks which conversations were seen since their last activity, so the home
/// list can show a blue dot like Messages. The server does not move
/// `updated_at` when a task finishes, so activity is recorded by the store when
/// the poller sees a conversation change state. The first run seeds every
/// existing conversation as read, which avoids a wall of dots on install.
@MainActor
final class UnreadStore: ObservableObject {
    private static let readKey = "slawbot.lastRead"
    private static let activityKey = "slawbot.activity"
    private static let seededKey = "slawbot.lastReadSeededAt"
    private static let limit = 400

    @Published private(set) var lastRead: [String: Date]
    @Published private(set) var activity: [String: Date]

    init() {
        lastRead = Self.load(Self.readKey)
        activity = Self.load(Self.activityKey)
    }

    func isUnread(_ conversation: Conversation) -> Bool {
        guard conversation.status != .archived else { return false }
        let changed = activity[conversation.id] ?? .distantPast
        if changed > (lastRead[conversation.id] ?? .distantPast) { return true }
        // A conversation created after the first run counts as new.
        guard let seededAt = Self.seededAt else { return false }
        return (conversation.createdAt ?? conversation.updatedDate) > seededAt
    }

    /// Something happened in a conversation the user is not looking at.
    func markActivity(_ conversationId: String, at date: Date = Date()) {
        guard activity[conversationId] ?? .distantPast < date else { return }
        activity[conversationId] = date
        persist()
    }

    func markRead(_ conversation: Conversation) {
        markRead(conversation, at: Date())
    }

    func markRead(_ conversation: Conversation, at date: Date) {
        guard lastRead[conversation.id] ?? .distantPast < date else { return }
        lastRead[conversation.id] = date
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
        lastRead.removeValue(forKey: conversationId)
        activity.removeValue(forKey: conversationId)
        persist()
    }

    private static var seededAt: Date? {
        let value = UserDefaults.standard.double(forKey: seededKey)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    private func persist() {
        trim(&lastRead)
        trim(&activity)
        UserDefaults.standard.set(lastRead.times, forKey: Self.readKey)
        UserDefaults.standard.set(activity.times, forKey: Self.activityKey)
    }

    private func trim(_ marks: inout [String: Date]) {
        guard marks.count > Self.limit else { return }
        let keep = marks.sorted { $0.value > $1.value }.prefix(Self.limit)
        marks = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    private static func load(_ key: String) -> [String: Date] {
        guard let stored = UserDefaults.standard.dictionary(forKey: key) else { return [:] }
        return stored.compactMapValues { value in
            (value as? Double).map(Date.init(timeIntervalSince1970:))
        }
    }
}

private extension Dictionary where Key == String, Value == Date {
    var times: [String: Double] {
        mapValues { $0.timeIntervalSince1970 }
    }
}
