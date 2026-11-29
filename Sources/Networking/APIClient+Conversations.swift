import Foundation

extension APIClient {
    func searchConversations(limit: Int = 100, pageId: String? = nil) async throws -> ConversationPage {
        do {
            return try await searchPage(limit: limit, pageId: pageId, sort: "UPDATED_AT_DESC")
        } catch APIError.server(let status, _) where status == 422 {
            return try await searchPage(limit: limit, pageId: pageId, sort: nil)
        }
    }

    /// Walks `next_page_id` until the list ends or the page cap is hit.
    /// A failed page returns what was already collected.
    func loadRemainingConversations(
        after pageId: String?,
        limit: Int = 100,
        maxPages: Int = 8
    ) async -> (items: [Conversation], nextPageId: String?) {
        var items: [Conversation] = []
        var pageId = pageId
        var pages = 0
        while let current = pageId, pages < maxPages {
            guard let page = try? await searchConversations(limit: limit, pageId: current) else {
                return (items, pageId)
            }
            items.append(contentsOf: page.items)
            pageId = page.nextPageId
            pages += 1
            if page.items.isEmpty { break }
        }
        return (items, pageId)
    }

    private func searchPage(limit: Int, pageId: String?, sort: String?) async throws -> ConversationPage {
        var query = [URLQueryItem(name: "limit", value: String(min(limit, 100)))]
        if let sort { query.append(URLQueryItem(name: "sort_order", value: sort)) }
        if let pageId, !pageId.isEmpty {
            query.append(URLQueryItem(name: "page_id", value: pageId))
        }
        return try await get("api/v1/app-conversations/search", query: query)
    }
}
