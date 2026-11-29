import Foundation

extension AppStore {
    /// One conversation per pass. Executing rows go first so the list can show
    /// what the agent is doing without opening a socket per thread.
    func scheduleBackfill() {
        guard backfillAllowed, Date().timeIntervalSince(lastBackfill) > 8 else { return }
        lastBackfill = Date()
        Task { await refreshOnePreview() }
    }

    private func refreshOnePreview() async {
        guard backfillAllowed, let client else { return }
        guard let conversation = nextPreviewTarget() else { return }
        backfillAllowed = false
        defer { backfillAllowed = true }

        var items = (try? await client.events(conversationId: conversation.id, limit: 30, recent: true)) ?? []
        if items.isEmpty {
            items = await runtimeSnapshot(for: conversation)
        }
        guard !items.isEmpty else { return }
        applyPreview(items, conversation: conversation)
    }

    private func nextPreviewTarget() -> Conversation? {
        if let running = conversations.first(where: { $0.isExecuting && $0.id != openChatId }) {
            return running
        }
        return conversations
            .filter { $0.status == .running && $0.id != openChatId }
            .sorted { lhs, rhs in
                let left = previews.preview(for: lhs.id)?.date ?? .distantPast
                let right = previews.preview(for: rhs.id)?.date ?? .distantPast
                return left < right
            }
            .first
    }

    private func runtimeSnapshot(for conversation: Conversation) async -> [[String: Any]] {
        guard runtime.allowsRequest(),
              let client,
              let key = conversation.sessionApiKey, !key.isEmpty,
              let base = RuntimeURL.resolve(
                conversation: conversation,
                serverBase: client.baseURL,
                override: runtimeOverride
              ) else { return [] }
        do {
            let items = try await RuntimeClient.events(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                limit: 25,
                recent: true
            )
            runtime.succeeded()
            return items
        } catch {
            runtime.failed()
            return []
        }
    }

    private func applyPreview(_ jsonItems: [[String: Any]], conversation: Conversation) {
        let events = jsonItems.compactMap(RawEvent.init(json:)).sorted { $0.timestamp < $1.timestamp }
        let output = ChatTimelineBuilder.build(
            orderedEvents: events,
            pending: [],
            isExecuting: conversation.isExecuting,
            executionStatus: conversation.executionStatus
        )
        activity.record(
            conversation.isExecuting || output.activity.showsCard ? output.activity : .idle,
            for: conversation.id
        )
        guard let last = output.items.reversed().compactMap({ item -> MessageItem? in
            if case .message(let message) = item, !message.isPending { return message }
            return nil
        }).first else { return }
        let previous = previews.preview(for: conversation.id)?.text
        previews.record(
            last.text,
            isUser: last.role == "user",
            date: last.timestamp ?? conversation.updatedDate,
            for: conversation.id
        )
        if conversation.id != openChatId, let previous, previous != last.text.trimmed {
            unread.markActivity(conversation.id)
        }
    }
}
