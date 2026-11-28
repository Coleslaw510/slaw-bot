import Foundation

enum ChatTimelineBuilder {
    struct Output {
        let items: [TimelineItem]
        let isWorking: Bool
    }

    static func build(
        events: [RawEvent],
        pending: [MessageItem],
        canChat: Bool,
        isExecuting: Bool
    ) -> Output {
        let sorted = events.sorted {
            if $0.timestamp == $1.timestamp { return $0.id < $1.id }
            return $0.timestamp < $1.timestamp
        }

        var items: [TimelineItem] = []
        var actionIndex: [String: Int] = [:]

        for event in sorted {
            if event.isMessage, let text = event.text {
                let role = event.role ?? event.source
                items.append(.message(MessageItem(
                    id: event.id,
                    role: role,
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false
                )))
                continue
            }

            if let errorText = event.errorText {
                items.append(.error(ErrorItem(id: event.id, text: errorText)))
                continue
            }

            if event.isAction {
                let tool = ToolItem(
                    id: event.id,
                    toolName: event.toolName ?? "Tool",
                    kind: event.toolKind ?? "",
                    detail: event.detail ?? "",
                    output: "",
                    exitCode: nil,
                    failed: false,
                    isObservation: false,
                    timestamp: event.timestamp
                )
                let index = items.count
                items.append(.tool(tool))
                actionIndex[event.id] = index
                if let callId = event.toolCallId {
                    actionIndex["call:\(callId)"] = index
                }
                continue
            }

            if event.isObservation {
                let actionId = event.actionId ?? event.toolCallId
                if let actionId,
                   let index = actionIndex[actionId] ?? actionIndex["call:\(actionId)"],
                   case .tool(var tool) = items[index] {
                    tool.output = event.output ?? ""
                    tool.exitCode = event.exitCode
                    tool.failed = event.failed
                    tool.isObservation = true
                    items[index] = .tool(tool)
                } else {
                    items.append(.tool(ToolItem(
                        id: event.id,
                        toolName: event.toolName ?? "Result",
                        kind: event.toolKind ?? "",
                        detail: "",
                        output: event.output ?? "",
                        exitCode: event.exitCode,
                        failed: event.failed,
                        isObservation: true,
                        timestamp: event.timestamp
                    )))
                }
                continue
            }

        }

        items.append(contentsOf: pending.map { .message($0) })
        let working = working(items: items, pending: pending, canChat: canChat, isExecuting: isExecuting)
        return Output(items: items, isWorking: working)
    }

    private static func working(
        items: [TimelineItem],
        pending: [MessageItem],
        canChat: Bool,
        isExecuting: Bool
    ) -> Bool {
        guard canChat else { return false }
        if pending.contains(where: { $0.isPending }) { return true }
        guard let last = items.last else { return isExecuting }
        switch last {
        case .message(let message):
            return message.isUser && isExecuting
        case .tool(let tool):
            let name = "\(tool.kind) \(tool.toolName)".lowercased()
            return isExecuting && !name.contains("finish")
        case .error:
            return false
        }
    }
}
