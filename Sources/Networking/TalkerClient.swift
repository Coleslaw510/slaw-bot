import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The talker lives on the same host as the OpenHands app server, on port
/// 8010. Deriving it from the configured server keeps one address for the
/// user to maintain, and matches how the memory screen already works.
enum TalkerEndpoint {
    static let port = 8010

    static func url(from serverBaseURL: URL?) -> URL? {
        guard let serverBaseURL,
              var components = URLComponents(url: serverBaseURL, resolvingAgainstBaseURL: false)
        else { return nil }
        components.port = port
        guard let url = components.url, url.host != nil else { return nil }
        return url
    }
}

enum TalkerError: LocalizedError, Equatable {
    case badURL
    case invalidResponse
    case server(status: Int, message: String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "Set your server address in Settings to use the talker."
        case .invalidResponse:
            return "The talker returned an unexpected response."
        case .server(let status, let message):
            return message.isEmpty
                ? "The talker is unavailable (HTTP \(status))."
                : String(message.prefix(200))
        case .transport:
            return "Can't reach the talker. Check Tailscale and try again."
        case .decoding:
            return "The talker sent a reply the app could not read."
        }
    }
}

struct TalkerChatRequest: Encodable, Equatable, Sendable {
    let message: String
}

/// `reply` is the only field voice mode needs. The task fields are decoded
/// leniently so a talker change, a null `task_id`, or an added memory field
/// never breaks the reply.
struct TalkerChatReply: Decodable, Equatable, Sendable {
    let reply: String
    let taskStarted: Bool
    let conversationId: String
    let taskId: Int?

    init(reply: String, taskStarted: Bool = false, conversationId: String = "", taskId: Int? = nil) {
        self.reply = reply
        self.taskStarted = taskStarted
        self.conversationId = conversationId
        self.taskId = taskId
    }

    enum CodingKeys: String, CodingKey {
        case reply
        case taskStarted = "task_started"
        case conversationId = "conversation_id"
        case taskId = "task_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reply = (try? container.decodeIfPresent(String.self, forKey: .reply)) ?? ""
        taskStarted = (try? container.decodeIfPresent(Bool.self, forKey: .taskStarted)) ?? false
        conversationId = (try? container.decodeIfPresent(String.self, forKey: .conversationId)) ?? ""
        if let number = try? container.decodeIfPresent(Int.self, forKey: .taskId) {
            taskId = number
        } else if let text = try? container.decodeIfPresent(String.self, forKey: .taskId) {
            taskId = Int(text)
        } else {
            taskId = nil
        }
    }
}

protocol TalkerTransporting: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

/// Thin wrapper so the client can be tested with a fake transport. A raw
/// `URLSession` cannot conform directly because its `data(for:delegate:)`
/// method takes a second parameter.
struct URLSessionTransport: TalkerTransporting {
    let session: URLSession

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

/// Small client for the talker's `/chat` endpoint. Voice chat goes through the
/// talker, never straight to OpenHands, so the talker can answer small talk and
/// decide when real work starts.
struct TalkerClient: Sendable {
    let baseURL: URL
    var transport: any TalkerTransporting
    var timeout: TimeInterval

    init(baseURL: URL, transport: any TalkerTransporting, timeout: TimeInterval = 30) {
        self.baseURL = baseURL
        self.transport = transport
        self.timeout = timeout
    }

    func chat(_ message: String) async throws -> TalkerChatReply {
        let body: Data
        do {
            body = try JSONEncoder().encode(TalkerChatRequest(message: message))
        } catch {
            throw TalkerError.decoding(error.localizedDescription)
        }
        let data = try await post("chat", body: body)
        do {
            return try Self.decoder.decode(TalkerChatReply.self, from: data)
        } catch {
            throw TalkerError.decoding(error.localizedDescription)
        }
    }

    private func post(_ path: String, body: Data) async throws -> Data {
        var request = URLRequest(url: url(path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let result: (Data, URLResponse)
        do {
            result = try await transport.data(for: request)
        } catch {
            throw TalkerError.transport(error.localizedDescription)
        }
        guard let http = result.1 as? HTTPURLResponse else {
            throw TalkerError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw TalkerError.server(status: http.statusCode, message: Self.detail(result.0))
        }
        return result.0
    }

    private func url(_ path: String) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        let base = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extra = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + [base, extra].filter { !$0.isEmpty }.joined(separator: "/")
        return components.url ?? baseURL.appendingPathComponent(path)
    }

    private static let decoder: JSONDecoder = {
        // Explicit snake_case keys, so no key strategy is applied twice.
        JSONDecoder()
    }()

    private static func detail(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        if let detail = object["detail"] as? String { return detail }
        if let message = object["message"] as? String { return message }
        return ""
    }
}
