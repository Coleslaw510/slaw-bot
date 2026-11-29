import Foundation

extension APIClient {
    func events(
        conversationId: String,
        limit: Int = 100,
        since: Date? = nil,
        recent: Bool = false
    ) async throws -> [[String: Any]] {
        do {
            return try await eventPage(
                conversationId: conversationId,
                limit: limit,
                since: since,
                recent: recent
            )
        } catch APIError.server(let status, _) where status == 422 && recent {
            return try await eventPage(
                conversationId: conversationId,
                limit: limit,
                since: since,
                recent: false
            )
        }
    }

    private func eventPage(
        conversationId: String,
        limit: Int,
        since: Date?,
        recent: Bool
    ) async throws -> [[String: Any]] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if recent && since == nil {
            query.append(URLQueryItem(name: "sort_order", value: "TIMESTAMP_DESC"))
        }
        if let since {
            query.append(URLQueryItem(name: "timestamp__gte", value: JSONCoding.serverTimestamp(since)))
        }
        let data = try await perform(
            "GET",
            "api/v1/conversation/\(conversationId)/events/search",
            query: query
        )
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["items"] as? [[String: Any]] else {
            return []
        }
        return items
    }
}
