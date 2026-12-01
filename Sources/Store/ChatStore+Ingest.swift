import Foundation

extension ChatStore {
    /// Applies a whole network page in one pass: one sort, one rebuild.
    func ingestBatch(_ jsonItems: [[String: Any]]) {
        guard !jsonItems.isEmpty else { return }
        var status = conversation.executionStatus
        var changed = false
        var pendingChanged = false
        var fresh: [RawEvent] = []
        var borrowed: [String: Int] = [:]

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
            if !event.isHidden { noteServerTime(event.timestamp) }
            if event.executionStatus != nil {
                noteStatus(event.executionStatus, at: event.timestamp)
            }
            guard !event.isHidden, events[event.id] == nil else { continue }

            fresh.append(event)
            changed = true

            if event.isMessage, event.role == "user",
               let match = pending.first(where: { sameTurn($0.text, event.text ?? "") }) {
                borrowed[event.id] = match.sequence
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

        if !fresh.isEmpty {
            fresh.sort { lhs, rhs in
                let gap = lhs.timestamp.timeIntervalSince(rhs.timestamp)
                if abs(gap) > 1 { return lhs.timestamp < rhs.timestamp }
                return lhs.id < rhs.id
            }
            for var event in fresh {
                event.sequence = borrowed[event.id] ?? takeSequence()
                events[event.id] = event
                ordered.append(event)
            }
            needsReorder = true
        }

        if status != conversation.executionStatus {
            conversation.executionStatus = status
            changed = true
        }
        if changed || pendingChanged {
            rebuild()
        }
        if changed {
            noteHistoryFound()
            persistHistory()
        }
    }

    func ingest(_ json: [String: Any]) {
        ingestBatch([json])
    }

    /// Reads events straight from the sandbox runtime. Used when the server
    /// returns no history, which happens on deployments that do not mirror
    /// events into the app server store.
    ///
    /// `full` ignores the cursor. `oldest` reads from the start of the
    /// conversation in time order, which is where the user's own messages are.
    func runtimeEvents(limit: Int, full: Bool = false, oldest: Bool = false) async -> [[String: Any]] {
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
        let since = full || oldest ? nil : lastEventTimestamp
        do {
            let items = try await RuntimeClient.events(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                limit: limit,
                since: since,
                recent: !oldest && (full || since == nil)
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
        // The cache is merged first, so the reply placeholder is always the last
        // line. Appending it before the merge could leave cached messages below it.
        var items = mergeCached(output.items)
        if let indicator = ReplyIndicator.make(
            timeline: items,
            pending: pending,
            events: ordered,
            conversationId: conversation.id,
            isExecuting: conversation.isExecuting
        ) {
            items.append(.message(indicator))
        }
        let decorated = decorate(items)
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
                sequence: message.sequence,
                thumbnails: thumbs
            ))
        }
    }

    /// Feeds the home list: the newest visible line becomes the row subtitle.
    /// The local reply placeholder is skipped, because it is not real text.
    func recordPreview(_ items: [TimelineItem]) {
        guard let app else { return }
        for item in items.reversed() {
            guard case .message(let message) = item,
                  !message.isPending,
                  !message.isTyping,
                  !message.text.trimmed.isEmpty else { continue }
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
            isPending: false,
            sequence: placeholder.sequence
        )
        rebuild()
        persistHistory()
    }

    @discardableResult
    func removePending(matching text: String?) -> Bool {
        guard let text = text?.trimmed, !text.isEmpty else { return false }
        guard let index = pending.firstIndex(where: { item in
            sameTurn(item.text, text)
        }) else {
            return false
        }
        pending.remove(at: index)
        return true
    }

    /// The server echo often differs by blank lines or a wrapped URL.
    private func sameTurn(_ local: String, _ remote: String) -> Bool {
        let left = local.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let right = remote.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right || right.hasPrefix(left) || left.hasPrefix(right) { return true }
        return left.count > 24 && (right.contains(left) || left.contains(right))
    }
}
