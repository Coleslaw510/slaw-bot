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
        isExecuting: Bool,
        executionStatus: String?,
        now: Date = Date(),
        lastSignal: Date = .distantPast
    ) -> Output {
        var items: [TimelineItem] = []
        var lastReply: String?

        func append(id: String, role: String, text: String, timestamp: Date?, isPending: Bool) {
            let body = text.trimmed
            guard !body.isEmpty else { return }
            if role == "user" {
                lastReply = nil
            } else if !isPending, body == lastReply {
                return
            }
            if role != "user" { lastReply = body }
            items.append(.message(MessageItem(
                id: id,
                role: role,
                text: text,
                timestamp: timestamp,
                isPending: isPending
            )))
        }

        for event in orderedEvents {
            if event.isMessage, let text = event.text {
                append(
                    id: event.id,
                    role: event.role ?? event.source,
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false
                )
                continue
            }
            if event.errorText != nil {
                continue
            }
            guard event.isAction, let text = event.humanText else { continue }
            append(id: "action-\(event.id)", role: "assistant", text: text, timestamp: event.timestamp, isPending: false)
        }

        for message in pending {
            append(
                id: message.id,
                role: message.role,
                text: message.text,
                timestamp: message.timestamp,
                isPending: message.isPending
            )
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
}
