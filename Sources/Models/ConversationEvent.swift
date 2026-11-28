import Foundation

struct RawEvent {
    let id: String
    let timestamp: Date
    let kind: String
    let source: String
    let role: String?
    let text: String?
    let toolName: String?
    let toolKind: String?
    let toolCallId: String?
    let actionId: String?
    let detail: String?
    let output: String?
    let exitCode: Int?
    let failed: Bool
    let errorText: String?
    let executionStatus: String?

    init?(json: [String: Any]) {
        let kind = json["kind"] as? String ?? ""
        let source = json["source"] as? String ?? ""
        let message = json["llm_message"] as? [String: Any]
            ?? json["message"] as? [String: Any]

        var role: String? = message?["role"] as? String
        var text: String? = nil
        if let message {
            text = Self.text(from: message["content"] ?? message["text"])
        }
        if text == nil {
            text = Self.text(from: json["content"])
        }
        if role == nil, source == "user" || source == "assistant" {
            role = source
        }

        var toolName = json["tool_name"] as? String
        var toolKind: String? = nil
        var detail: String? = nil
        var output: String? = nil
        var exitCode: Int? = nil
        var failed = false

        if let action = json["action"] as? [String: Any] {
            toolKind = action["kind"] as? String
            if toolName == nil {
                toolName = Self.label(fromKind: toolKind, suffix: "Action")
            }
            detail = Self.firstString(in: action, keys: [
                "command", "path", "url", "query", "code", "content",
                "message", "thought", "plan", "text"
            ])
        }

        if let observation = json["observation"] as? [String: Any] {
            toolKind = observation["kind"] as? String ?? toolKind
            if toolName == nil {
                toolName = Self.label(fromKind: toolKind, suffix: "Observation")
            }
            output = Self.firstString(in: observation, keys: [
                "content", "output", "stdout", "text", "result", "error", "message"
            ])
            exitCode = Self.intValue(observation["exit_code"])
                ?? Self.intValue(observation["return_code"])
            failed = (exitCode ?? 0) != 0 || observation["error"] != nil
        }

        if let error = json["error"] as? String, !error.isEmpty {
            failed = true
            if output == nil { output = error }
        }

        var errorText: String? = nil
        if kind.lowercased().contains("error") {
            errorText = Self.firstString(in: json, keys: ["detail", "message", "error", "msg"])
                ?? "The agent reported an error."
        }

        if kind.isEmpty && text == nil && errorText == nil { return nil }

        self.id = json["id"] as? String ?? UUID().uuidString
        self.timestamp = JSONCoding.isoDate(json["timestamp"]) ?? Date()
        self.kind = kind
        self.source = source
        self.role = role
        self.text = text
        self.toolName = toolName
        self.toolKind = toolKind
        self.toolCallId = json["tool_call_id"] as? String
        self.actionId = json["action_id"] as? String
        // Tool output is trimmed hard, but a reply that arrives as a finish or
        // message action is conversation text and must not be cut short.
        let replyLimit = Self.isReply(kind: toolKind, name: toolName) ? 20_000 : 1500
        self.detail = detail.map { String($0.prefix(replyLimit)) }
        self.output = output.map { String($0.prefix(4000)) }
        self.exitCode = exitCode
        self.failed = failed
        self.errorText = errorText
        // ConversationStateUpdateEvent carries {key, value}; other events may
        // nest the whole state under "value".
        let key = json["key"] as? String
        var status: String? = nil
        if key == "execution_status", let raw = json["value"] as? String {
            status = raw
        } else if let state = json["value"] as? [String: Any] {
            status = state["execution_status"] as? String
        }
        self.executionStatus = status?.lowercased()
    }

    private var lowerKind: String { kind.lowercased() }

    var isHidden: Bool {
        let hidden = [
            "systemprompt", "conversationstateupdate", "tokenevent",
            "streamingdelta", "condensation", "hookexecution",
            "pauseevent", "interruptevent"
        ]
        return hidden.contains { lowerKind.contains($0) }
    }

    var isMessage: Bool {
        text != nil && !(text?.isEmpty ?? true)
    }

    var isObservation: Bool {
        lowerKind.contains("observation") || output != nil
            || (source == "environment" && actionId != nil)
    }

    var isAction: Bool {
        guard !isObservation else { return false }
        return lowerKind.contains("action") || (source == "agent" && detail != nil)
    }

    /// Actions whose payload is a chat reply rather than machine work. Their
    /// text is shown as a normal message; every other tool stays hidden.
    var isMessageAction: Bool {
        Self.isReply(kind: toolKind, name: toolName)
    }

    var isFinishAction: Bool {
        "\(toolKind ?? "") \(toolName ?? "")".lowercased().contains("finish")
    }

    /// Human-readable text carried by a finish/message action, nil for tools.
    var humanText: String? {
        guard isMessageAction, let text = detail?.trimmed, !text.isEmpty else { return nil }
        return text
    }

    static func isReply(kind: String?, name: String?) -> Bool {
        let label = "\(kind ?? "") \(name ?? "")".lowercased()
        return label.contains("finish") || label.contains("message")
    }

    private static func text(from any: Any?) -> String? {
        if let string = any as? String {
            return string.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let array = any as? [[String: Any]] {
            let parts = array.compactMap { block -> String? in
                guard (block["type"] as? String) == "text" else { return nil }
                return block["text"] as? String
            }
            let joined = parts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
        }
        if let block = any as? [String: Any] {
            return text(from: block["text"] ?? block["content"])
        }
        return nil
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
            if let value = dict[key] as? [String: Any],
               let nested = firstString(in: value, keys: ["text", "content", "message"]) {
                return nested
            }
            if let value = dict[key] as? [[String: Any]] {
                let texts = value.compactMap { $0["text"] as? String }
                if !texts.isEmpty { return texts.joined(separator: "\n") }
            }
        }
        return nil
    }

    private static func label(fromKind kind: String?, suffix: String) -> String? {
        guard let kind, !kind.isEmpty else { return nil }
        let stripped = kind.replacingOccurrences(of: suffix, with: "")
        return stripped.isEmpty ? nil : stripped
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let value = any as? Int { return value }
        if let value = any as? NSNumber { return value.intValue }
        if let value = any as? String { return Int(value) }
        return nil
    }
}

enum TimelineItem: Identifiable, Equatable {
    case message(MessageItem)
    case tool(ToolItem)
    case error(ErrorItem)

    var id: String {
        switch self {
        case .message(let item): return item.id
        case .tool(let item): return item.id
        case .error(let item): return item.id
        }
    }
}

struct MessageItem: Identifiable, Equatable {
    let id: String
    let role: String
    let text: String
    let timestamp: Date?
    let isPending: Bool

    var isUser: Bool { role == "user" }
}

struct ToolItem: Identifiable, Equatable {
    let id: String
    let toolName: String
    let kind: String
    let detail: String
    var output: String
    var exitCode: Int?
    var failed: Bool
    var isObservation: Bool
    let timestamp: Date?
}

struct ErrorItem: Identifiable, Equatable {
    let id: String
    let text: String
}
