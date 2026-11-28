import Foundation

enum DraftStore {
    private static let prefix = "slawbot.draft."

    private static func key(for conversationId: String) -> String {
        prefix + conversationId
    }

    static func load(for conversationId: String) -> String {
        UserDefaults.standard.string(forKey: key(for: conversationId)) ?? ""
    }

    static func save(_ text: String, for conversationId: String) {
        let defaults = UserDefaults.standard
        if text.isEmpty {
            defaults.removeObject(forKey: key(for: conversationId))
        } else {
            defaults.set(text, forKey: key(for: conversationId))
        }
    }

    static func clear(for conversationId: String) {
        UserDefaults.standard.removeObject(forKey: key(for: conversationId))
    }
}
