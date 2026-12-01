import Foundation

/// Builds the transcript. Only conversation messages are kept. Tool calls
/// stay off the thread; the activity card is the one status line.
enum ChatTimelineBuilder {
    struct Output {
        let items: [TimelineItem]
        let activity: AgentActivity
    }

    static func build(
        orderedEvents: [RawEvent],
        pending: [MessageItem],
        local: [MessageItem] = [],
        isExecuting: Bool,
        executionStatus: String?,
        now: Date = Date(),
        lastSignal: Date = .distantPast
    ) -> Output {
        var items: [TimelineItem] = []
        var lastReply: String?
        // The app server and the runtime socket each echo the user's message
        // with a different id, so the second copy used to land after the reply.
        // Drop a user line only when it repeats an earlier one within a few
        // seconds; two genuine "try again" messages are minutes apart.
        var seenUser: [(key: String, at: Date)] = []

        func append(id: String, role: String, text: String, timestamp: Date?, isPending: Bool, sequence: Int) {
            let body = text.trimmed
            guard !body.isEmpty else { return }
            if role == "user" {
                let key = Self.normalized(body)
                let at = timestamp ?? .distantPast
                if seenUser.contains(where: { $0.key == key && abs($0.at.timeIntervalSince(at)) < 5 }) {
                    return
                }
                seenUser.append((key, at))
                lastReply = nil
            } else {
                if !isPending, body == lastReply { return }
                lastReply = body
            }
            items.append(.message(MessageItem(
                id: id,
                role: role,
                text: text,
                timestamp: timestamp,
                isPending: isPending,
                sequence: sequence
            )))
        }

        for event in orderedEvents {
            if event.isMessage, let text = event.text {
                append(
                    id: event.id,
                    role: event.role ?? event.source,
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false,
                    sequence: event.sequence
                )
                continue
            }
            if event.errorText != nil {
                continue
            }
            guard event.isAction, let text = event.humanText else { continue }
            append(
                id: "action-\(event.id)",
                role: "assistant",
                text: text,
                timestamp: event.timestamp,
                isPending: false,
                sequence: event.sequence
            )
        }

        for message in pending {
            append(
                id: message.id,
                role: message.role,
                text: message.text,
                timestamp: message.timestamp,
                isPending: message.isPending,
                sequence: message.sequence
            )
        }

        // Voice turns come from the talker, not the sandbox, so they are kept
        // here and shown after the sandbox transcript.
        for message in local {
            append(
                id: message.id,
                role: message.role,
                text: message.text,
                timestamp: message.timestamp,
                isPending: message.isPending,
                sequence: message.sequence
            )
        }
        items.sort { lhs, rhs in
            let left = time(of: lhs)
            let right = time(of: rhs)
            if left != right { return left < right }
            let leftSeq = sequence(of: lhs)
            let rightSeq = sequence(of: rhs)
            if leftSeq != rightSeq { return leftSeq < rightSeq }
            return id(of: lhs) < id(of: rhs)
        }

        let hasPending = pending.contains { $0.isPending }
        let status = isExecuting ? (executionStatus ?? "running") : executionStatus
        let activity = AgentActivityBuilder.build(
            events: orderedEvents,
            executionStatus: hasPending ? "running" : status,
            hasPending: hasPending,
            now: now,
            lastSignal: lastSignal
        )
        return Output(items: items, activity: activity)
    }

    private static func sequence(of item: TimelineItem) -> Int {
        if case .message(let message) = item { return message.sequence }
        return 0
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Sort key: the server timestamp. A sent message is stamped in server time
    /// when it is created, so it keeps its place above the reply that follows.
    private static func time(of item: TimelineItem) -> Date {
        guard case .message(let message) = item else { return .distantPast }
        return message.timestamp ?? .distantPast
    }

    private static func id(of item: TimelineItem) -> String { item.id }
}
