import Foundation

extension AppStore {
    /// The largest page the server accepts. A normal conversation fits in one
    /// read, which is what makes reopening a chat show its history.
    var eventsLimit: Int { 100 }

    func events(
        conversationId: String,
        since: Date? = nil,
        recent: Bool = false
    ) async throws -> [[String: Any]] {
        guard let client else { throw APIError.badURL }
        return try await client.events(
            conversationId: conversationId,
            limit: eventsLimit,
            since: since,
            recent: recent
        )
    }
}
