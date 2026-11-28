import Foundation

enum DeepSeekError: LocalizedError {
    case badKey
    case http(Int, String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .badKey:
            return "Check your DeepSeek API key."
        case .http(let status, let message):
            if status == 401 || status == 403 {
                return "DeepSeek rejected that API key."
            }
            return message.isEmpty ? "DeepSeek error (HTTP \(status))." : message
        case .transport(let message):
            return message
        case .decoding(let message):
            return "Could not read the DeepSeek response. \(message)"
        }
    }
}

struct DeepSeekClient {
    let apiKey: String

    static let balanceURL = URL(string: "https://api.deepseek.com/user/balance")!
    static let usageURL = URL(string: "https://platform.deepseek.com/usage")!

    func fetchBalance() async throws -> DeepSeekBalance {
        let key = apiKey.trimmed
        guard !key.isEmpty else { throw DeepSeekError.badKey }

        var request = URLRequest(url: Self.balanceURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DeepSeekError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekError.transport("The server returned an unexpected response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DeepSeekError.http(http.statusCode, Self.message(data))
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(DeepSeekBalance.self, from: data)
        } catch {
            throw DeepSeekError.decoding(error.localizedDescription)
        }
    }

    private static func message(_ data: Data) -> String {
        guard let dataObject = try? JSONSerialization.jsonObject(with: data),
              let object = dataObject as? [String: Any] else {
            return String(data: data, encoding: .utf8) ?? ""
        }
        if let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return message
        }
        return (object["message"] as? String) ?? ""
    }
}
