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
    private var talkerClient: APIClient? {
        guard let base = client?.baseURL,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.port = 8010
        guard let talkerURL = components.url else { return nil }
        return APIClient(baseURLString: talkerURL.absoluteString, token: "")
    }

    /// Voice chat talks to the talker, never to OpenHands. The talker is on the
    /// configured host, so no second address is needed. It is reachable only
    /// over Tailscale, so the OpenHands token is not sent.
    var voiceClient: TalkerClient? {
        guard let url = TalkerEndpoint.url(from: client?.baseURL) else { return nil }
        return TalkerClient(baseURL: url, transport: URLSessionTransport(session: NetworkSession.shared))
    }

    func loadMemory() async {
        guard let client = talkerClient else { return }
        do {
            memoryContent = try await client.loadMemory().content
        } catch {
            if lastError == nil { lastError = error.localizedDescription }
        }
    }

    func saveMemory(_ content: String) async throws {
        guard let client = talkerClient else { throw APIError.badURL }
        memoryContent = try await client.saveMemory(content: content).content
    }
}
