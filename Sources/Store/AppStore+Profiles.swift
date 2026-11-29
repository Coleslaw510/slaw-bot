import Foundation

extension AppStore {
    func profile(named name: String?) -> LLMProfile? {
        guard let name else { return nil }
        return profiles.first { $0.name == name }
    }

    func modelName(for profileName: String?) -> String {
        profile(named: profileName)?.model ?? activeModel
    }

    @discardableResult
    func saveProfile(
        name: String,
        model: String,
        apiKey: String,
        baseURL: String,
        activate: Bool
    ) async throws -> String {
        guard let client else { throw APIError.badURL }
        let message = try await client.saveProfile(
            name: name.trimmed,
            model: model,
            apiKey: apiKey,
            baseURL: baseURL
        )
        if activate {
            try await client.activateProfile(name: name.trimmed)
        }
        await loadSettings()
        return message
    }

    func deleteProfile(named name: String) async throws {
        guard let client else { throw APIError.badURL }
        try await client.deleteProfile(name: name)
        if activeProfile == name { activeProfile = nil }
        await loadSettings()
    }

    /// Applies a saved profile to one conversation. The server records the
    /// switch on the conversation, so later turns keep the same model.
    func switchProfile(_ conversation: Conversation, to name: String) async throws -> Conversation {
        guard let client else { throw APIError.badURL }
        try await client.switchProfile(conversationId: conversation.id, profile: name)
        ConversationModelChoice.set(name, for: conversation.id)
        let updated = try await client.conversation(id: conversation.id)
        if let index = conversations.firstIndex(where: { $0.id == updated.id }) {
            conversations[index] = updated
        }
        return updated
    }
}
