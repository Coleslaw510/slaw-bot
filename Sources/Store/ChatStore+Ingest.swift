import Foundation

extension ChatStore {
    /// Applies a whole network page in one pass: one sort, one rebuild.
    func ingestBatch(_ jsonItems: [[String: Any]]) {
        guard !jsonItems.isEmpty else { return }
        var status = conversation.executionStatus
        var changed = false
        var pendingChanged = false

        for json in jsonItems {
            guard let event = RawEvent(json: json) else { continue }
            if let reported = event.executionStatus { status = reported }
            guard !event.isHidden, events[event.id] == nil else { continue }

            events[event.id] = event
            ordered.append(event)
            needsReorder = true
            changed = true

            if event.isMessage, event.role == "user" {
                pendingChanged = removePending(matching: event.text) || pendingChanged
            }
            if event.source == "user" || event.isAction {
                status = "running"
            } else if event.isMessage, event.role == "assistant" {
                status = "finished"
            }
            if event.timestamp > (lastEventTimestamp ?? .distantPast) {
                lastEventTimestamp = event.timestamp
            }
        }

        if status != conversation.executionStatus {
            conversation.executionStatus = status
            changed = true
        }
        if changed || pendingChanged {
            rebuild()
        }
    }

    func ingest(_ json: [String: Any]) {
        ingestBatch([json])
    }

    /// Reads events straight from the sandbox runtime. Used when the server
    /// returns no history, which happens on deployments that do not mirror
    /// events into the app server store.
    func runtimeEvents(limit: Int) async -> [[String: Any]] {
        guard runtimeFailures < 3,
              let app,
              let key = conversation.sessionApiKey, !key.isEmpty,
              let base = RuntimeURL.resolve(
                conversation: conversation,
                serverBase: app.baseURL,
                override: app.runtimeOverride
              ) else {
            return []
        }
        do {
            let items = try await RuntimeClient.events(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                limit: limit,
                since: lastEventTimestamp
            )
            runtimeFailures = 0
            return items
        } catch {
            runtimeFailures += 1
            return []
        }
    }

    func rebuild() {
        if needsReorder {
            ordered.sort { lhs, rhs in
                lhs.timestamp == rhs.timestamp ? lhs.id < rhs.id : lhs.timestamp < rhs.timestamp
            }
            needsReorder = false
        }
        let output = ChatTimelineBuilder.build(
            orderedEvents: ordered,
            pending: pending,
            canChat: conversation.status.canChat,
            isExecuting: conversation.isExecuting
        )
        if output.items != timeline { timeline = output.items }
        if output.isWorking != isWorking { isWorking = output.isWorking }
        recordPreview(output.items)
    }

    /// Feeds the home list: the newest visible line becomes the row subtitle.
    private func recordPreview(_ items: [TimelineItem]) {
        guard let app else { return }
        for item in items.reversed() {
            guard case .message(let message) = item, !message.isPending else { continue }
            app.previews.record(
                message.text,
                isUser: message.role == "user",
                date: message.timestamp ?? Date(),
                for: conversation.id
            )
            return
        }
    }

    func markSent(_ placeholder: MessageItem) {
        guard let index = pending.firstIndex(where: { $0.id == placeholder.id }) else { return }
        conversation.executionStatus = "running"
        pending[index] = MessageItem(
            id: placeholder.id,
            role: placeholder.role,
            text: placeholder.text,
            timestamp: placeholder.timestamp,
            isPending: false
        )
        rebuild()
    }

    @discardableResult
    func removePending(matching text: String?) -> Bool {
        guard let text = text?.trimmed, !text.isEmpty,
              let index = pending.firstIndex(where: { $0.text.trimmed == text }) else {
            return false
        }
        pending.remove(at: index)
        return true
    }
}
