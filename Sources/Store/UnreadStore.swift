import Foundation

/// Tracks which conversations changed since the user last opened them.
/// The server does not move `updated_at` when a task finishes, and a cold
/// launch used to forget anything that happened while the app was closed.
/// Snapshots of status, timestamp, and preview are persisted so the next
/// launch can still raise the blue badge.
@MainActor
final class UnreadStore: ObservableObject {
    private static let readKey = "slawbot.lastRead"
    private static let activityKey = "slawbot.activity"
    private static let snapshotKey = "slawbot.readSnapshots"
    private static let seenKey = "slawbot.seenPreview"
    private static let baselineKey = "slawbot.seenBaselined"
    private static let seededKey = "slawbot.lastReadSeededAt"
    private static let limit = 400

    struct Snapshot: Codable, Equatable {
        var execution: String
        var updatedAt: Double
        var preview: String
    }

    @Published private(set) var lastRead: [String: Date]
    @Published private(set) var activity: [String: Date]
    private var snapshots: [String: Snapshot]
    /// Fingerprint of the assistant line the user has actually seen.
    private var seen: [String: String]

    init() {
        lastRead = Self.loadDates(Self.readKey)
        activity = Self.loadDates(Self.activityKey)
        snapshots = Self.loadSnapshots()
        seen = Self.loadSeen()
    }

    func isUnread(_ conversation: Conversation, preview: MessagePreview?) -> Bool {
        guard conversation.status != .archived else { return false }
        guard let preview, !preview.isUser else { return false }
        guard UserDefaults.standard.bool(forKey: Self.baselineKey) else { return false }
        guard let known = seen[conversation.id] else { return true }
        return known != Self.fingerprint(preview.text)
    }

    func unreadCount(in conversations: [Conversation], previews: [String: MessagePreview]) -> Int {
        conversations.reduce(0) { $0 + (isUnread($1, preview: previews[$1.id]) ? 1 : 0) }
    }

    func markActivity(_ conversationId: String, at date: Date = Date()) {
        guard activity[conversationId] ?? .distantPast < date else { return }
        activity[conversationId] = date
        persistMarks()
    }

    func markRead(_ conversation: Conversation, preview: MessagePreview? = nil) {
        markRead(conversation, at: Date(), preview: preview)
    }

    func markRead(_ conversation: Conversation, at date: Date, preview: MessagePreview? = nil) {
        if let preview, !preview.isUser {
            seen[conversation.id] = Self.fingerprint(preview.text)
        } else if seen[conversation.id] == nil {
            seen[conversation.id] = ""
        }
        persistSeen()
        guard lastRead[conversation.id] ?? .distantPast < date else { return }
        lastRead[conversation.id] = date
        persistMarks()
    }

    /// Compares this refresh with the last one the phone actually stored.
    /// The first sight of the library (and the migration from older builds)
    /// records snapshots without badging, so install does not light up every row.
    func reconcile(
        _ conversations: [Conversation],
        previews: [String: MessagePreview],
        openChatId: String?,
        announceNew: Bool = true
    ) {
        if !UserDefaults.standard.bool(forKey: Self.baselineKey) {
            for conversation in conversations {
                if let preview = previews[conversation.id], !preview.isUser {
                    seen[conversation.id] = Self.fingerprint(preview.text)
                } else {
                    seen[conversation.id] = ""
                }
                snapshots[conversation.id] = snapshot(conversation, previews: previews)
            }
            UserDefaults.standard.set(true, forKey: Self.baselineKey)
            if Self.seededAt == nil {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.seededKey)
            }
            persistSeen()
            persistSnapshots()
            return
        }

        for conversation in conversations {
            snapshots[conversation.id] = snapshot(conversation, previews: previews)
            let preview = previews[conversation.id]
            if conversation.id == openChatId, let preview, !preview.isUser {
                seen[conversation.id] = Self.fingerprint(preview.text)
            } else if !announceNew, seen[conversation.id] == nil {
                seen[conversation.id] = preview.flatMap { $0.isUser ? nil : Self.fingerprint($0.text) } ?? ""
            }
        }
        persistSeen()
        persistSnapshots()
    }

    func seed(_ conversations: [Conversation]) {
        reconcile(conversations, previews: [:], openChatId: nil)
    }

    func forget(_ conversationId: String) {
        lastRead.removeValue(forKey: conversationId)
        activity.removeValue(forKey: conversationId)
        snapshots.removeValue(forKey: conversationId)
        seen.removeValue(forKey: conversationId)
        persistSeen()
        persistMarks()
        persistSnapshots()
    }

    private func snapshot(_ conversation: Conversation, previews: [String: MessagePreview]) -> Snapshot {
        Snapshot(
            execution: conversation.executionStatus ?? "",
            updatedAt: conversation.updatedDate.timeIntervalSince1970,
            preview: previews[conversation.id]?.text ?? ""
        )
    }

    private func changed(_ previous: Snapshot, _ next: Snapshot) -> Bool {
        if previous.execution != next.execution { return true }
        if next.updatedAt > previous.updatedAt + 1 { return true }
        if !previous.preview.isEmpty && previous.preview != next.preview { return true }
        return false
    }

    private static var seededAt: Date? {
        let value = UserDefaults.standard.double(forKey: seededKey)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    private func persistMarks() {
        trim(&lastRead)
        trim(&activity)
        UserDefaults.standard.set(lastRead.times, forKey: Self.readKey)
        UserDefaults.standard.set(activity.times, forKey: Self.activityKey)
    }

    private func persistSnapshots() {
        if snapshots.count > Self.limit {
            let keep = snapshots.keys.prefix(Self.limit)
            snapshots = snapshots.filter { keep.contains($0.key) }
        }
        guard let data = try? JSONEncoder().encode(snapshots) else { return }
        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
    }

    private func trim(_ marks: inout [String: Date]) {
        guard marks.count > Self.limit else { return }
        let keep = marks.sorted { $0.value > $1.value }.prefix(Self.limit)
        marks = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    private static func loadDates(_ key: String) -> [String: Date] {
        guard let stored = UserDefaults.standard.dictionary(forKey: key) else { return [:] }
        return stored.compactMapValues { value in
            let seconds: Double?
            if let number = value as? NSNumber {
                seconds = number.doubleValue
            } else if let number = value as? Double {
                seconds = number
            } else {
                seconds = nil
            }
            return seconds.map(Date.init(timeIntervalSince1970:))
        }
    }

    private static func fingerprint(_ text: String) -> String {
        let normalized = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var hash: UInt64 = 5381
        for byte in normalized.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(hash)
    }

    private static func loadSeen() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: seenKey),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func persistSeen() {
        guard let data = try? JSONEncoder().encode(seen) else { return }
        UserDefaults.standard.set(data, forKey: Self.seenKey)
    }

    private static func loadSnapshots() -> [String: Snapshot] {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey),
              let decoded = try? JSONDecoder().decode([String: Snapshot].self, from: data) else {
            return [:]
        }
        return decoded
    }
}

private extension Dictionary where Key == String, Value == Date {
    var times: [String: Double] {
        mapValues { $0.timeIntervalSince1970 }
    }
}
