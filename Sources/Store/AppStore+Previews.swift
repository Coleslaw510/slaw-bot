import Foundation

extension AppStore {
    /// Fills in home-list previews for conversations that have never been
    /// opened on this device. Runs a few at a time so a refresh stays cheap;
    /// the runtime is the only source of message text on this deployment.
    func scheduleBackfill() {
        guard backfillAllowed, Date().timeIntervalSince(lastBackfill) > 45 else { return }
        lastBackfill = Date()
        Task { await backfillPreviews() }
    }

    private func backfillPreviews(batch: Int = 3) async {
        guard backfillAllowed, let client else { return }
        let due = conversations.filter { conversation in
            guard conversation.status == .running,
                  !(conversation.sessionApiKey ?? "").isEmpty else { return false }
            guard let preview = previews.preview(for: conversation.id) else { return true }
            return preview.date < conversation.updatedDate
        }.prefix(batch)
        guard !due.isEmpty else { return }

        backfillAllowed = false
        defer { backfillAllowed = true }

        for conversation in due {
            guard let base = RuntimeURL.resolve(
                conversation: conversation,
                serverBase: client.baseURL,
                override: runtimeOverride
            ), let key = conversation.sessionApiKey else { continue }
            let items = (try? await RuntimeClient.events(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                limit: 40
            )) ?? []
            guard let last = Self.lastMessage(in: items) else { continue }
            previews.record(
                last.text,
                isUser: last.role == "user",
                date: last.timestamp ?? conversation.updatedDate,
                for: conversation.id
            )
        }
    }

    private static func lastMessage(in jsonItems: [[String: Any]]) -> MessageItem? {
        let events = jsonItems.compactMap(RawEvent.init(json:))
        let output = ChatTimelineBuilder.build(
            orderedEvents: events.sorted { $0.timestamp < $1.timestamp },
            pending: [],
            canChat: true,
            isExecuting: false
        )
        for item in output.items.reversed() {
            if case .message(let message) = item, !message.isPending {
                return message
            }
        }
        return nil
    }
}
