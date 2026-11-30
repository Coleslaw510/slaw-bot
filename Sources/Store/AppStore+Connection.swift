import Foundation

extension AppStore {
    func testRuntime() async -> String {
        guard let client else { return "Set a valid server address first." }
        guard let conversation = conversations.first(where: { $0.conversationUrl != nil && $0.sessionApiKey != nil }) else {
            return "Start a conversation first, then test the live runtime."
        }
        return await client.testRuntime(conversation: conversation, override: runtimeOverride)
    }

    func applyConnection(serverURL: String, token: String, runtimeOverride: String) async {
        self.serverURL = serverURL.trimmed
        self.accessToken = token.trimmed
        self.runtimeOverride = runtimeOverride.trimmed
        conversations = []
        settings = nil
        profiles = []
        activeProfile = nil
        secrets = []
        lastError = nil
        isReachable = false
        await refresh()
        await loadSettings()
    }
}


extension AppStore {
    func loadMemory() async {
        guard let client else { return }
        do {
            memoryContent = try await client.loadMemory().content
        } catch {
            if lastError == nil { lastError = error.localizedDescription }
        }
    }

    func saveMemory(_ content: String) async throws {
        guard let client else { throw APIError.badURL }
        memoryContent = try await client.saveMemory(content: content).content
    }
}
