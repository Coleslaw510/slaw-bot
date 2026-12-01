import Foundation

/// History loading. The app server mirrors events on some deployments and none
/// on others, and its newest page can hold only tool traffic. So this reads the
/// server first, then the sandbox runtime, which always holds the conversation.
/// The stored transcript paints the screen meanwhile.
extension ChatStore {
    func seedFromCache() {
        guard !cachedHistory.isEmpty else { return }
        if timeline.isEmpty {
            timeline = cachedHistory.map { .message($0) }
        }
        noteHistoryUnavailable(false)
        recordPreview(timeline)
    }

    func loadHistory() async {
        guard let app else { return }
        // `reached` means a source answered. A failed read and an empty chat look
        // the same on screen, and only the failed read deserves an error line.
        var reached = false
        var items: [[String: Any]] = []
        if let fetched = try? await app.events(conversationId: conversation.id, recent: true) {
            items = fetched
            reached = true
        }
        if !isComplete(items) {
            // A page can hold only tool traffic, or only the user's own message
            // (the server mirrors that one). Read the runtime for the rest: the
            // head for the start of the chat, the tail for the newest replies.
            let before = runtimeFailures
            let canRead = app.runtime.allowsRequest()
            let head = await runtimeEvents(limit: app.eventsLimit, oldest: true)
            // Skip the second round trip when the first one already failed, so a
            // blocked runtime costs three seconds instead of six.
            let blocked = head.isEmpty && runtimeFailures > before
            let tail: [[String: Any]] = blocked
                ? []
                : await runtimeEvents(limit: app.eventsLimit, full: true)
            items += head + tail
            if canRead && runtimeFailures == before { reached = true }
        }
        if !items.isEmpty {
            ingestBatch(items)
        }
        // A conversation created a moment ago is simply new, so it keeps the
        // friendly "Say hello" line instead of an error.
        let settled = (conversation.createdAt ?? .distantPast) < Date().addingTimeInterval(-300)
        noteHistoryUnavailable(timeline.isEmpty && !reached && settled)
    }

    /// The cache fills what the live read leaves out. A cached line is skipped
    /// when the live page already carries the same role and text within a few
    /// seconds, so a message is never shown twice. Nothing is thrown away for
    /// being "too new": a head or tail page can leave a gap in the middle, and
    /// dropping cached lines there would blank part of a chat.
    func mergeCached(_ items: [TimelineItem]) -> [TimelineItem] {
        guard !cachedHistory.isEmpty else { return items }
        let fresh = items.compactMap { item -> (key: String, time: Date)? in
            guard item.isRealMessage, case .message(let message) = item else { return nil }
            return (
                key(role: message.role, text: message.text),
                message.timestamp ?? .distantPast
            )
        }
        var merged = items
        for message in cachedHistory {
            let stamp = message.timestamp ?? .distantPast
            let identity = key(role: message.role, text: message.text)
            let repeated = fresh.contains { other in
                other.key == identity && abs(other.time.timeIntervalSince(stamp)) < 10
            }
            guard !repeated else { continue }
            merged.append(.message(message))
        }
        guard merged.count > items.count else { return items }
        return merged.sorted(by: Self.chronological)
    }

    private static func chronological(_ lhs: TimelineItem, _ rhs: TimelineItem) -> Bool {
        let left = messageTime(lhs)
        let right = messageTime(rhs)
        if left == right { return lhs.id < rhs.id }
        return left < right
    }

    private static func messageTime(_ item: TimelineItem) -> Date {
        guard case .message(let message) = item else { return .distantPast }
        return message.timestamp ?? .distantPast
    }

    private func key(role: String, text: String) -> String {
        let body = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return role + "\u{1F}" + body
    }

    /// Writes the visible messages to disk so the next open paints them at once.
    /// The in-memory copy is refreshed too, so a later merge uses what is shown.
    /// A poll that changes nothing skips the encode.
    func persistHistory() {
        let messages = timeline.compactMap { item -> MessageItem? in
            guard item.isRealMessage, case .message(let message) = item else { return nil }
            return message
        }
        guard !messages.isEmpty else { return }
        guard !sameMessages(messages, cachedHistory) else { return }
        cachedHistory = messages
        ChatHistoryStore.save(messages, for: conversation.id)
    }

    private func sameMessages(_ lhs: [MessageItem], _ rhs: [MessageItem]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { $0.id == $1.id && $0.text == $1.text }
    }

    /// A page is complete when it carries a whole exchange. The app server
    /// mirrors the user's message but not the reply, so "user message only" must
    /// still be topped up from the runtime.
    private func isComplete(_ items: [[String: Any]]) -> Bool {
        var user = false
        var reply = false
        for json in items {
            guard let event = RawEvent(json: json) else { continue }
            if event.humanText != nil { return true }
            guard event.isMessage else { continue }
            if event.role == "user" { user = true } else { reply = true }
        }
        return user && reply
    }
}
