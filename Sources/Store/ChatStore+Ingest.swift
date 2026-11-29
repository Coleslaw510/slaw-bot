import Foundation

extension ChatStore {
    /// Applies a whole network page in one pass: one sort, one rebuild.
    func ingestBatch(_ jsonItems: [[String: Any]]) {
        guard !jsonItems.isEmpty else { return }
        var status = conversation.executionStatus
        var changed = false
        var pendingChanged = false

        func noteStatus(_ next: String?, at date: Date) {
            guard let next, date >= statusAt else { return }
            statusAt = date
            status = next
        }

        for json in jsonItems {
            guard let event = RawEvent(json: json) else { continue }
            if event.isHeartbeat {
                if event.timestamp.timeIntervalSinceNow > -5 { noteSignal() }
                continue
            }
            if event.executionStatus != nil {
                noteStatus(event.executionStatus, at: event.timestamp)
            }
            guard !event.isHidden, events[event.id] == nil else { continue }

            events[event.id] = event
            ordered.append(event)
            needsReorder = true
            changed = true

            if event.isMessage, event.role == "user" {
                pendingChanged = removePending(matching: event.text) || pendingChanged
            }
            if event.isFinishAction || (event.isMessage && event.role == "assistant") {
                noteStatus("finished", at: event.timestamp)
            } else if event.source == "user" || event.isAction {
                noteStatus("running", at: event.timestamp)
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
              let app, app.runtime.allowsRequest(),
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
                since: lastEventTimestamp,
                recent: lastEventTimestamp == nil
            )
            runtimeFailures = 0
            app.runtime.succeeded()
            return items
        } catch {
            runtimeFailures += 1
            app.runtime.failed()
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
            isExecuting: conversation.isExecuting,
            executionStatus: conversation.executionStatus,
            lastSignal: lastSignal
        )
        let decorated = decorate(output.items)
        if decorated != timeline { timeline = decorated }
        if output.activity != activity { activity = output.activity }
        if output.activity.isLive != isWorking { isWorking = output.activity.isLive }
        app?.activity.record(output.activity, for: conversation.id)
        recordPreview(decorated)
    }

    func noteSignal() {
        let now = Date()
        guard now.timeIntervalSince(lastSignal) > 0.4 || lastSignal == .distantPast else { return }
        lastSignal = now
    }

    private func decorate(_ items: [TimelineItem]) -> [TimelineItem] {
        items.map { item in
            guard case .message(let message) = item, message.isUser, message.thumbnails.isEmpty else {
                return item
            }
            guard let thumbs = thumbs.first(where: { key, _ in
                message.text == key || message.text.hasPrefix(key) || key.hasPrefix(message.text)
            })?.value, !thumbs.isEmpty else { return item }
            return .message(MessageItem(
                id: message.id,
                role: message.role,
                text: message.text,
                timestamp: message.timestamp,
                isPending: message.isPending,
                thumbnails: thumbs
            ))
        }
    }

    /// Feeds the home list: the newest visible line becomes the row subtitle.
    private func recordPreview(_ items: [TimelineItem]) {
        guard let app else { return }
        for item in items.reversed() {
            guard case .message(let message) = item, !message.isPending else { continue }
            let previous = app.previews.preview(for: conversation.id)?.text
            app.previews.record(
                message.text,
                isUser: message.role == "user",
                date: message.timestamp ?? Date(),
                for: conversation.id
            )
            if conversation.id != app.openChatId, let previous, previous != message.text.trimmed {
                app.unread.markActivity(conversation.id)
            }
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
        guard let text = text?.trimmed, !text.isEmpty else { return false }
        guard let index = pending.firstIndex(where: { item in
            let body = item.text.trimmed
            return !body.isEmpty && (text == body || text.hasPrefix(body))
        }) else {
            return false
        }
        pending.remove(at: index)
        return true
    }
}
