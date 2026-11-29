import Foundation

/// Remembers which LLM profile a conversation was started with, so the chip in
/// the chat header shows the same model next time it opens.
enum ConversationModelChoice {
    private static let keyPrefix = "slawbot.chatProfile."
    private static let newChatKey = "slawbot.newChatProfile"

    static func profile(for conversationId: String) -> String? {
        let value = UserDefaults.standard.string(forKey: keyPrefix + conversationId)
        guard let value, !value.trimmed.isEmpty else { return nil }
        return value
    }

    static func set(_ name: String?, for conversationId: String) {
        let key = keyPrefix + conversationId
        if let name, !name.trimmed.isEmpty {
            UserDefaults.standard.set(name, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    static var newChatProfile: String? {
        get {
            let value = UserDefaults.standard.string(forKey: newChatKey)
            guard let value, !value.trimmed.isEmpty else { return nil }
            return value
        }
        set {
            if let newValue, !newValue.trimmed.isEmpty {
                UserDefaults.standard.set(newValue, forKey: newChatKey)
            } else {
                UserDefaults.standard.removeObject(forKey: newChatKey)
            }
        }
    }
}
