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
    static func send(
        base: URL,
        conversationId: String,
        sessionKey: String,
        text: String
    ) async throws {
        guard let url = RuntimeURL.endpoint(
            base: base,
            "api/conversations/\(conversationId)/events"
        ) else {
            throw APIError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(sessionKey, forHTTPHeaderField: "X-Session-API-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "role": "user",
            "content": [["type": "text", "text": text]],
            "run": true
        ])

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
            throw APIError.server(
                status: http.statusCode,
                message: "The live runtime rejected the message."
            )
        }
    }
}
