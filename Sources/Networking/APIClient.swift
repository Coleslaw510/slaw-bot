import Foundation

enum APIError: LocalizedError {
    case badURL
    case invalidResponse
    case server(status: Int, message: String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "That server address is not valid."
        case .invalidResponse:
            return "The server returned an unexpected response."
        case .server(let status, let message):
            if status == 401 || status == 403 {
                return "Not authorized. Check your access token in Settings."
            }
            return message.isEmpty ? "Server error (HTTP \(status))." : message
        case .transport(let message):
            return message
        case .decoding(let message):
            return "Could not read the server response. \(message)"
        }
    }
}

struct APIClient {
    let baseURL: URL
    let token: String

    init?(baseURLString: String, token: String) {
        var raw = baseURLString.trimmed
        guard !raw.isEmpty else { return nil }
        if !raw.contains("://") { raw = "http://" + raw }
        guard let url = URL(string: raw), url.host != nil else { return nil }
        self.baseURL = url
        self.token = token.trimmed
    }

    struct ConversationPage: Decodable {
        let items: [Conversation]
        let nextPageId: String?
    }

    func searchConversations(limit: Int = 50) async throws -> [Conversation] {
        let page: ConversationPage = try await get(
            "api/v1/app-conversations/search",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
        return page.items
    }

    func conversation(id: String) async throws -> Conversation {
        let items: [Conversation] = try await get(
            "api/v1/app-conversations",
            query: [URLQueryItem(name: "ids", value: id)]
        )
        guard let conversation = items.first else {
            throw APIError.server(status: 404, message: "Conversation not found.")
        }
        return conversation
    }

    func createConversation(title: String, prompt: String, model: String?) async throws -> StartTask {
        var body: [String: Any] = [:]
        if !title.trimmed.isEmpty { body["title"] = title.trimmed }
        if let model, !model.isEmpty { body["llm_model"] = model }
        if !prompt.trimmed.isEmpty {
            body["initial_message"] = [
                "role": "user",
                "content": [["type": "text", "text": prompt.trimmed]],
                "run": true
            ]
        }
        return try await send("POST", "api/v1/app-conversations", json: body)
    }

    func startTask(id: String) async throws -> StartTask? {
        let items: [StartTask?] = try await get(
            "api/v1/app-conversations/start-tasks",
            query: [URLQueryItem(name: "ids", value: id)]
        )
        return items.compactMap { $0 }.first
    }

    func deleteConversation(id: String) async throws {
        do {
            _ = try await perform("DELETE", "api/v1/app-conversations/\(id)", timeout: 90)
        } catch APIError.server(let status, _) where status == 404 {
            return
        }
    }

    func pauseSandbox(id: String) async throws {
        _ = try await perform("POST", "api/v1/sandboxes/\(id)/pause", timeout: 45)
    }

    func resumeSandbox(id: String) async throws {
        _ = try await perform("POST", "api/v1/sandboxes/\(id)/resume", timeout: 60)
    }

    func renameConversation(id: String, title: String) async throws -> Conversation {
        try await send("PATCH", "api/v1/app-conversations/\(id)", json: ["title": title])
    }

    func sendMessage(conversationId: String, text: String) async throws {
        let body: [String: Any] = [
            "role": "user",
            "content": [["type": "text", "text": text]],
            "run": true
        ]
        _ = try await perform(
            "POST",
            "api/v1/app-conversations/\(conversationId)/send-message",
            json: body,
            timeout: 25
        )
    }

    func events(conversationId: String, limit: Int = 100, since: Date? = nil) async throws -> [[String: Any]] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let since {
            query.append(URLQueryItem(name: "timestamp__gte", value: JSONCoding.serverTimestamp(since)))
        }
        let data = try await perform(
            "GET",
            "api/v1/conversation/\(conversationId)/events/search",
            query: query
        )
        guard let dataObject = try? JSONSerialization.jsonObject(with: data),
              let object = dataObject as? [String: Any],
              let items = object["items"] as? [[String: Any]] else {
            return []
        }
        return items
    }

    func checkConnection() async throws {
        _ = try await perform("GET", "api/v1/users/me", timeout: 15)
    }

    func raw(_ path: String) async throws -> Data {
        try await perform("GET", path, timeout: 15)
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await perform("GET", path, query: query)
        do {
            return try JSONCoding.makeDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    func send<T: Decodable>(
        _ method: String,
        _ path: String,
        json: Any
    ) async throws -> T {
        let data = try await perform(method, path, json: json)
        do {
            return try JSONCoding.makeDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    func perform(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        json: Any? = nil,
        timeout: TimeInterval = 30
    ) async throws -> Data {
        let url = try makeURL(path, query: query)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = result.1 as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.server(status: http.statusCode, message: Self.errorMessage(result.0))
        }
        return result.0
    }

    private func makeURL(_ path: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.badURL
        }
        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extraPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let joined = [basePath, extraPath].filter { !$0.isEmpty }.joined(separator: "/")
        components.path = "/" + joined
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.badURL }
        return url
    }

    private static func errorMessage(_ data: Data) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        if let dataObject = try? JSONSerialization.jsonObject(with: data),
           let object = dataObject as? [String: Any] {
            if let detail = object["detail"] as? String { return detail }
            if let detail = object["detail"] as? [[String: Any]] {
                let messages = detail.compactMap { $0["msg"] as? String }
                if !messages.isEmpty { return messages.joined(separator: "\n") }
            }
            if let message = object["message"] as? String { return message }
        }
        return String(raw.prefix(400))
    }
}
