import Foundation

enum RuntimeURL {
    static func resolve(conversation: Conversation, serverBase: URL?, override: String?) -> URL? {
        var scheme = serverBase?.scheme ?? "http"
        var host = serverBase?.host
        var port = serverBase?.port
        var basePath = ""

        if let raw = conversation.conversationUrl,
           let url = URL(string: raw),
           let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            scheme = parts.scheme ?? scheme
            host = parts.host ?? host
            port = parts.port
            if let range = parts.path.range(of: "/api/conversations") {
                basePath = String(parts.path[..<range.lowerBound])
            }
            if parts.host == "localhost" || parts.host == "127.0.0.1" {
                host = serverBase?.host ?? host
                scheme = serverBase?.scheme ?? scheme
            }
        }

        if let override = override?.trimmed, !override.isEmpty {
            var value = override
            if value.contains("{port}") {
                let runtimePort = conversation.runtimeURL?.port
                value = value.replacingOccurrences(
                    of: "{port}",
                    with: runtimePort.map(String.init) ?? ""
                )
            }
            if !value.contains("://") { value = "\(scheme)://\(value)" }
            if let url = URL(string: value),
               let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                scheme = parts.scheme ?? scheme
                host = parts.host ?? host
                port = parts.port
                if parts.path.count > 1 { basePath = parts.path }
            }
        }

        guard let host, !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        components.path = basePath
        return components.url
    }

    static func websocket(base: URL, conversationId: String, sessionKey: String) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = base.scheme == "https" ? "wss" : "ws"
        let prefix = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = ["/", prefix, "sockets/events/\(conversationId)"]
            .filter { !$0.isEmpty && $0 != "/" }
            .joined(separator: "/")
        components.path = "/" + path
        components.queryItems = [
            URLQueryItem(name: "resend_all", value: "true"),
            URLQueryItem(name: "session_api_key", value: sessionKey)
        ]
        return components.url
    }

    static func endpoint(base: URL, _ path: String) -> URL? {
        let baseString = base.absoluteString.hasSuffix("/")
            ? base.absoluteString
            : base.absoluteString + "/"
        return URL(string: baseString + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }
}

enum RuntimeClient {
    static func events(
        base: URL,
        conversationId: String,
        sessionKey: String,
        limit: Int = 100,
        since: Date? = nil,
        recent: Bool = false
    ) async throws -> [[String: Any]] {
        guard var url = RuntimeURL.endpoint(
            base: base,
            "api/conversations/\(conversationId)/events/search"
        ) else { throw APIError.badURL }

        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if recent && since == nil {
            query.append(URLQueryItem(name: "sort_order", value: "TIMESTAMP_DESC"))
        }
        if let since {
            query.append(URLQueryItem(name: "timestamp__gte", value: JSONCoding.serverTimestamp(since)))
        }
        url.append(queryItems: query)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(sessionKey, forHTTPHeaderField: "X-Session-API-Key")

        let result: (Data, URLResponse)
        do {
            result = try await NetworkSession.shared.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        if let http = result.1 as? HTTPURLResponse, http.statusCode == 422, recent {
            return try await events(
                base: base,
                conversationId: conversationId,
                sessionKey: sessionKey,
                limit: limit,
                since: since,
                recent: false
            )
        }
        guard let http = result.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.invalidResponse
        }
        guard let object = try? JSONSerialization.jsonObject(with: result.0),
              let dictionary = object as? [String: Any],
              let items = dictionary["items"] as? [[String: Any]] else {
            return []
        }
        return items
    }

    static func send(
        base: URL,
        conversationId: String,
        sessionKey: String,
        text: String
    ) async throws {
        try await send(
            base: base,
            conversationId: conversationId,
            sessionKey: sessionKey,
            blocks: [["type": "text", "text": text]]
        )
    }

    static func send(
        base: URL,
        conversationId: String,
        sessionKey: String,
        blocks: [[String: Any]]
    ) async throws {
        guard let url = RuntimeURL.endpoint(
            base: base,
            "api/conversations/\(conversationId)/events"
        ) else {
            throw APIError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = blocks.count > 1 ? 60 : 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(sessionKey, forHTTPHeaderField: "X-Session-API-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "role": "user",
            "content": blocks,
            "run": true
        ])

        let result: (Data, URLResponse)
        do {
            result = try await NetworkSession.shared.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = result.1 as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.server(
                status: http.statusCode,
                message: "The live runtime rejected the message."
            )
        }
    }
}
