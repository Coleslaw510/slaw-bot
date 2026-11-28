import Foundation

struct MessagePreview: Codable, Equatable {
    var text: String
    var isUser: Bool
    var date: Date

    var singleLine: String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    }
}

/// Last line of each conversation, cached locally so the home list can show it
/// like a messages app. The OpenHands app server returns no events on some
/// deployments, so previews are learned from chats opened in this app and from
/// a small runtime backfill, then reused.
@MainActor
final class PreviewStore: ObservableObject {
    private static let key = "slawbot.previews"
    private static let limit = 300

    @Published private(set) var entries: [String: MessagePreview]

    init() {
        entries = Self.load()
    }

    func preview(for conversationId: String) -> MessagePreview? {
        entries[conversationId]
    }

    func record(_ text: String, isUser: Bool, date: Date, for conversationId: String) {
        let body = text.trimmed
        guard !body.isEmpty else { return }
        // Keep the newest line: older events arrive when history loads.
        if let existing = entries[conversationId] {
            if existing.date > date { return }
            if existing.date == date && existing.text == body { return }
        }
        entries[conversationId] = MessagePreview(text: body, isUser: isUser, date: date)
        persist()
    }

    func forget(_ conversationId: String) {
        guard entries.removeValue(forKey: conversationId) != nil else { return }
        persist()
    }

    private func persist() {
        if entries.count > Self.limit {
            let keep = entries.sorted { $0.value.date > $1.value.date }.prefix(Self.limit)
            entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private static func load() -> [String: MessagePreview] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: MessagePreview].self, from: data) else {
            return [:]
        }
        return decoded
    }
}
