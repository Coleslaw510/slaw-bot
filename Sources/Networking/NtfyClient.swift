import Foundation

struct NtfyMessage {
    let title: String
    let body: String
    let priority: Int
    let tags: [String]
}

enum NtfyError: LocalizedError {
    case invalidTopic
    case invalidServer
    case rejected(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidTopic:
            return "The topic is empty or has characters ntfy does not allow."
        case .invalidServer:
            return "The ntfy server address is not a valid URL."
        case .rejected(let code, let detail):
            if code == 401 || code == 403 {
                return "The server rejected the request (\(code)). Check the access token and that the topic is not reserved."
            }
            if code == 404 {
                return "Topic not found on that server (\(code))."
            }
            return "ntfy returned \(code). \(detail.prefix(120))"
        }
    }
}

/// Publishes to an ntfy topic over HTTPS. Our app needs no push entitlement:
/// the ntfy app on the phone owns the APNs registration, and ntfy's server
/// forwards the message to it.
struct NtfyClient {
    let server: String
    let topic: String
    let token: String

    func send(_ message: NtfyMessage) async throws {
        guard NotifySettings.isValidTopic(topic) else { throw NtfyError.invalidTopic }
        let base = NotifySettings.split(server: server, topic: topic).server
        // JSON publishing posts to the server root with the topic in the body.
        // Posting to /{topic} would send the JSON as the message text.
        guard let url = URL(string: base.hasSuffix("/") ? base : base + "/") else {
            throw NtfyError.invalidServer
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        // JSON publishing keeps titles UTF-8 safe; ntfy documents it as
        // POST /{topic} with a JSON body.
        let payload: [String: Any] = [
            "topic": topic,
            "title": message.title,
            "message": message.body,
            "priority": message.priority,
            "tags": message.tags
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw NtfyError.rejected(code, String(data: data.prefix(200), encoding: .utf8) ?? "")
        }
    }
}
