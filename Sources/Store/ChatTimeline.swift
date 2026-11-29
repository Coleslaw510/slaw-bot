import Foundation

/// Builds the transcript and the live status card from the same events.
/// Messages stay as bubbles. Tool calls become compact rows. The activity
/// card carries the current plan, the thought, and the action in progress.
enum ChatTimelineBuilder {
    struct Output {
        let items: [TimelineItem]
        let activity: AgentActivity
    }

    static func build(
        orderedEvents: [RawEvent],
        pending: [MessageItem],
        isExecuting: Bool,
        executionStatus: String?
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
            if let errorText = event.errorText {
                items.append(.error(ErrorItem(id: event.id, text: errorText)))
                continue
            }
            if event.isObservation {
                attach(event, to: &items)
                continue
            }
            guard event.isAction else { continue }
            if let text = event.humanText {
                append(id: "action-\(event.id)", role: "assistant", text: text, timestamp: event.timestamp, isPending: false)
            }
            if !event.isMessageAction {
                items.append(.tool(makeTool(event)))
            }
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
            hasPending: hasPending
        )
        return Output(items: items, activity: activity)
    }

    private static func makeTool(_ event: RawEvent) -> ToolItem {
        let title = event.summary?.trimmed
            ?? event.toolName?.trimmed
            ?? "Tool"
        return ToolItem(
            id: "tool-\(event.toolCallId ?? event.id)",
            title: AgentActivity.clip(title, limit: 80),
            toolName: event.toolName ?? "",
            kind: event.toolKind ?? event.kind,
            detail: toolBody(event),
            output: "",
            exitCode: nil,
            failed: false,
            isObservation: false,
            timestamp: event.timestamp
        )
    }

    private static func toolBody(_ event: RawEvent) -> String {
        if !event.steps.isEmpty {
            return event.steps.map { step in
                let mark = step.isDone ? "done" : (step.isCurrent ? "now" : "todo")
                return "\(mark)  \(step.title)"
            }.joined(separator: "\n")
        }
        var lines: [String] = []
        if let thought = event.thought?.trimmed, !thought.isEmpty, thought != event.summary {
            lines.append(Self.cut(thought, limit: 280))
        }
        if let detail = event.detail?.trimmed, !detail.isEmpty, detail != event.thought, detail != event.summary {
            lines.append(Self.cut(detail, limit: 400))
        }
        return lines.joined(separator: "\n")
    }

    private static func cut(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }

    private static func attach(_ event: RawEvent, to items: inout [TimelineItem]) {
        let preferred = ["tool-\(event.toolCallId ?? "")", "tool-\(event.actionId ?? "")"]
        let matched = items.lastIndex { item in
            guard case .tool = item else { return false }
            return preferred.contains(item.id)
        }
        let fallback = items.lastIndex { item in
            if case .tool = item { return true }
            return false
        }
        guard let index = matched ?? fallback, case .tool(var tool) = items[index] else { return }
        if let output = event.output?.trimmed, !output.isEmpty {
            tool.output = Self.cut(output, limit: 1200)
        }
        tool.exitCode = event.exitCode ?? tool.exitCode
        tool.failed = event.failed || tool.failed
        tool.isObservation = true
        items[index] = .tool(tool)
    }
}
