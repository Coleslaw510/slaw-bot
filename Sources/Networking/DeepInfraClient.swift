import Foundation

enum DeepInfraError: LocalizedError {
    case badKey
    case http(Int, String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .badKey:
            return "Add a DeepInfra API key first."
        case .http(let status, let message):
            if status == 401 || status == 403 {
                return "DeepInfra rejected that key, or it lacks the billing:read scope."
            }
            return message.isEmpty ? "DeepInfra error (HTTP \(status))." : message
        case .transport(let message):
            return message
        case .decoding(let message):
            return "Could not read the DeepInfra response. \(message)"
        }
    }
}

struct DeepInfraClient {
    let apiKey: String

    static let base = URL(string: "https://api.deepinfra.com")!
    static let usageURL = URL(string: "https://deepinfra.com/dash/usage")!

    func usage(monthsBack: Int = 2) async throws -> DeepInfraUsage {
        var components = URLComponents(
            url: Self.base.appendingPathComponent("payment/usage"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "from", value: "current-\(max(0, monthsBack))")
        ]
        guard let url = components?.url else { throw DeepInfraError.transport("Bad usage URL.") }
        return try await get(url)
    }

    /// Optional: only works when the key carries the `billing:read` scope.
    func checklist() async throws -> DeepInfraChecklist {
        try await get(Self.base.appendingPathComponent("payment/checklist"))
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        let key = apiKey.trimmed
        guard !key.isEmpty else { throw DeepInfraError.badKey }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DeepInfraError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw DeepInfraError.transport("DeepInfra returned an unexpected response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DeepInfraError.http(http.statusCode, Self.message(data))
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw DeepInfraError.decoding(error.localizedDescription)
        }
    }

    private static func message(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8) ?? ""
        }
        if let detail = object["detail"] as? String { return detail }
        return (object["message"] as? String) ?? ""
    }
}
