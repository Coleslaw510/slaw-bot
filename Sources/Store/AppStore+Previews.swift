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

    /// Refreshes the three stalest previews per pass, so a row that just
    /// changed bubbles back to the front without touching every runtime at once.
    private func backfillPreviews(batch: Int = 3) async {
        guard backfillAllowed, let client else { return }
        let live = conversations.filter { conversation in
            conversation.status == .running
                && !(conversation.sessionApiKey ?? "").isEmpty
                && conversation.runtimeURL != nil
        }
        guard !live.isEmpty else { return }

        backfillAllowed = false
        defer { backfillAllowed = true }

        let slice = live.sorted { lhs, rhs in
            let left = previews.preview(for: lhs.id)?.date ?? .distantPast
            let right = previews.preview(for: rhs.id)?.date ?? .distantPast
            return left < right
        }.prefix(batch)

        for conversation in slice {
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
