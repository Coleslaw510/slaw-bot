import Foundation

extension RuntimeClient {
    /// Copies a phone file into the sandbox. The query-parameter route is the
    /// one the agent server tests; the path route is the older OpenAPI shape.
    static func upload(
        base: URL,
        sessionKey: String,
        absolutePath: String,
        filename: String,
        mime: String,
        data: Data
    ) async throws {
        do {
            try await postFile(
                base: base,
                sessionKey: sessionKey,
                path: "api/file/upload",
                query: [URLQueryItem(name: "path", value: absolutePath)],
                filename: filename,
                mime: mime,
                data: data
            )
        } catch APIError.server(let status, _) where status == 404 || status == 405 {
            let suffix = absolutePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            try await postFile(
                base: base,
                sessionKey: sessionKey,
                path: "api/file/upload/\(suffix)",
                query: [],
                filename: filename,
                mime: mime,
                data: data
            )
        }
    }

    private static func postFile(
        base: URL,
        sessionKey: String,
        path: String,
        query: [URLQueryItem],
        filename: String,
        mime: String,
        data: Data
    ) async throws {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw APIError.badURL
        }
        let prefix = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extra = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + [prefix, extra].filter { !$0.isEmpty }.joined(separator: "/")
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.badURL }

        let boundary = "SlawBot\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(sessionKey, forHTTPHeaderField: "X-Session-API-Key")
        request.httpBody = multipart(boundary: boundary, filename: filename, mime: mime, data: data)

        let result: (Data, URLResponse)
        do {
            result = try await NetworkSession.shared.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = result.1 as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: result.0, encoding: .utf8) ?? ""
            throw APIError.server(status: http.statusCode, message: String(message.prefix(240)))
        }
    }

    private static func multipart(boundary: String, filename: String, mime: String, data: Data) -> Data {
        let safeName = filename.replacingOccurrences(of: "\"", with: "")
        var body = Data()
        body.appendUTF8("--\(boundary)\r\n")
        body.appendUTF8("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n")
        body.appendUTF8("Content-Type: \(mime)\r\n\r\n")
        body.append(data)
        body.appendUTF8("\r\n--\(boundary)--\r\n")
        return body
    }
}

private extension Data {
    mutating func appendUTF8(_ string: String) {
        append(Data(string.utf8))
    }
}
