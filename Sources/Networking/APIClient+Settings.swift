import Foundation

extension APIClient {
    func loadSettings() async throws -> ServerSettingsResponse {
        try await get("api/v1/settings")
    }

    func updateLLM(model: String, apiKey: String, baseURL: String) async throws {
        var llm: [String: Any] = [:]
        if !model.trimmed.isEmpty { llm["model"] = model.trimmed }
        if !apiKey.trimmed.isEmpty { llm["api_key"] = apiKey.trimmed }
        if baseURL.trimmed.isEmpty {
            llm["base_url"] = NSNull()
        } else {
            llm["base_url"] = baseURL.trimmed
        }
        guard !llm.isEmpty else { return }
        _ = try await perform(
            "POST",
            "api/v1/settings",
            json: ["agent_settings_diff": ["llm": llm]]
        )
    }

    func models(query: String, verifiedOnly: Bool, limit: Int = 60) async throws -> ModelPage {
        var items = [URLQueryItem(name: "limit", value: String(limit))]
        if !query.trimmed.isEmpty {
            items.append(URLQueryItem(name: "query", value: query.trimmed))
        }
        if verifiedOnly {
            items.append(URLQueryItem(name: "verified__eq", value: "true"))
        }
        return try await get("api/v1/config/models/search", query: items)
    }

    func providers() async throws -> [ProviderOption] {
        let page: ProviderPage = try await get(
            "api/v1/config/providers/search",
            query: [URLQueryItem(name: "limit", value: "100")]
        )
        return page.items
    }

    func profiles() async throws -> ProfilesResponse {
        try await get("api/v1/settings/profiles")
    }

    func activateProfile(name: String) async throws {
        _ = try await perform(
            "POST",
            "api/v1/settings/profiles/\(Self.pathSegment(name))/activate"
        )
    }

    /// Creates or replaces a saved profile. The OpenHands server keeps the
    /// stored key when `apiKey` is blank, so editing a model does not wipe it.
    func saveProfile(
        name: String,
        model: String,
        apiKey: String,
        baseURL: String
    ) async throws -> String {
        var llm: [String: Any] = ["model": model.trimmed]
        if !apiKey.trimmed.isEmpty {
            llm["api_key"] = apiKey.trimmed
        }
        llm["base_url"] = baseURL.trimmed.isEmpty ? NSNull() : baseURL.trimmed
        let data = try await perform(
            "POST",
            "api/v1/settings/profiles/\(Self.pathSegment(name))",
            json: ["include_secrets": true, "llm": llm],
            timeout: 45
        )
        let response = try JSONCoding.makeDecoder().decode(ProfileMutation.self, from: data)
        return response.message
    }

    func deleteProfile(name: String) async throws {
        _ = try await perform(
            "DELETE",
            "api/v1/settings/profiles/\(Self.pathSegment(name))",
            timeout: 45
        )
    }

    /// Points one running conversation at a saved profile. The choice is kept
    /// on the server, so the conversation keeps that model for later turns.
    func switchProfile(conversationId: String, profile: String) async throws {
        _ = try await perform(
            "POST",
            "api/v1/app-conversations/\(conversationId)/switch_profile",
            json: ["profile_name": profile],
            timeout: 60
        )
    }

    func secrets() async throws -> [SecretItem] {
        let page: SecretPage = try await get(
            "api/v1/secrets/search",
            query: [URLQueryItem(name: "limit", value: "100")]
        )
        return page.items
    }

    func createSecret(name: String, value: String, description: String) async throws {
        var body: [String: Any] = ["name": name, "value": value]
        if !description.trimmed.isEmpty { body["description"] = description }
        _ = try await perform("POST", "api/v1/secrets", json: body)
    }

    func deleteSecret(name: String) async throws {
        _ = try await perform("DELETE", "api/v1/secrets/\(Self.pathSegment(name))")
    }

    func testRuntime(conversation: Conversation, override: String?) async -> String {
        let base = RuntimeURL.resolve(
            conversation: conversation,
            serverBase: baseURL,
            override: override
        )
        guard let base, let key = conversation.sessionApiKey, !key.isEmpty else {
            return "No live runtime is available for this conversation yet."
        }
        guard let url = RuntimeURL.endpoint(
            base: base,
            "api/conversations/\(conversation.id)/events/count"
        ) else {
            return "That runtime address is not valid."
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(key, forHTTPHeaderField: "X-Session-API-Key")
        do {
            let (_, response) = try await NetworkSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return "No response from \(base.absoluteString)"
            }
            switch http.statusCode {
            case 200..<300:
                return "Live runtime reachable at \(base.host ?? "")\(base.port.map { ":\($0)" } ?? "")."
            case 401, 403:
                return "Runtime reached, but the session key was rejected."
            default:
                return "Runtime answered HTTP \(http.statusCode) at \(base.absoluteString)"
            }
        } catch {
            return "Could not reach \(base.absoluteString). \(error.localizedDescription)"
        }
    }

    private static func pathSegment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
