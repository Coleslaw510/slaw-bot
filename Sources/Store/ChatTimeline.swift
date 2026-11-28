import Foundation

/// Builds the chat transcript. Only conversation text survives: the agent's
/// tool calls and their output (terminal, file edits, search results) are
/// deliberately dropped so the chat stays short and readable. Progress is
/// shown by the "Working" indicator instead.
enum ChatTimelineBuilder {
    struct Output {
        let items: [TimelineItem]
        let isWorking: Bool
    }

    static func build(
        orderedEvents: [RawEvent],
        pending: [MessageItem],
        canChat: Bool,
        isExecuting: Bool
    ) -> Output {
        var items: [TimelineItem] = []
        var lastReply: String?
        var lastWasFinish = false
        var lastWasError = false

        func append(id: String, role: String, text: String, timestamp: Date?, isPending: Bool) {
            let body = text.trimmed
            guard !body.isEmpty else { return }
            // A finish action usually repeats the reply that already arrived as
            // a message event, so collapse consecutive identical replies.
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
                let role = event.role ?? event.source
                lastWasFinish = false
                lastWasError = false
                append(id: event.id, role: role, text: text, timestamp: event.timestamp, isPending: false)
                continue
            }

            if let errorText = event.errorText {
                lastWasError = true
                items.append(.error(ErrorItem(id: event.id, text: errorText)))
                continue
            }

            // Everything else is tool noise: actions and observations are
            // skipped, except replies that arrive as a finish/message action.
            guard event.isAction else { continue }
            lastWasFinish = event.isFinishAction
            lastWasError = false
            if let text = event.humanText {
                append(id: "action-\(event.id)", role: "assistant", text: text, timestamp: event.timestamp, isPending: false)
            }
        }

        for message in pending {
            append(id: message.id, role: message.role, text: message.text, timestamp: message.timestamp, isPending: message.isPending)
        }

        let hasPending = pending.contains { $0.isPending }
        let working = canChat && (hasPending || (isExecuting && !lastWasFinish && !lastWasError))
        return Output(items: items, isWorking: working)
    }
}
