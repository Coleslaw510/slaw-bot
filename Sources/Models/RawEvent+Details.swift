import Foundation

extension RawEvent {
    struct Details {
        var summary: String?
        var thought: String?
        var steps: [PlanStep]
        var isHeartbeat: Bool
    }

    /// Pulls the fields the timeline used to ignore: the action summary, the
    /// thought that precedes a tool call, and the task-tracker plan.
    static func details(json: [String: Any], action: [String: Any]?) -> Details {
        let kind = (json["kind"] as? String ?? "").lowercased()
        let heartbeat = kind.contains("streamingdelta") || kind.contains("tokenevent")
        let summary = (json["summary"] as? String)?.trimmed
        return Details(
            summary: summary.flatMap { $0.isEmpty ? nil : $0 },
            thought: thought(in: json).map { String($0.prefix(2000)) },
            steps: steps(in: action),
            isHeartbeat: heartbeat
        )
    }

    private static func thought(in json: [String: Any]) -> String? {
        if let text = text(from: json["thought"])?.trimmed, !text.isEmpty { return text }
        if let reasoning = json["reasoning_content"] as? String {
            let trimmed = reasoning.trimmed
            if !trimmed.isEmpty { return trimmed }
        }
        if let blocks = json["thinking_blocks"] as? [[String: Any]] {
            let parts = blocks.compactMap { $0["thinking"] as? String }.map { $0.trimmed }.filter { !$0.isEmpty }
            if !parts.isEmpty { return parts.joined(separator: "\n\n") }
        }
        return nil
    }

    private static func steps(in action: [String: Any]?) -> [PlanStep] {
        guard let list = action?["task_list"] as? [[String: Any]] else { return [] }
        return list.enumerated().compactMap { index, item in
            guard let title = (item["title"] as? String)?.trimmed, !title.isEmpty else { return nil }
            return PlanStep(
                id: "\(index)-\(title)",
                title: title,
                notes: (item["notes"] as? String)?.trimmed ?? "",
                status: (item["status"] as? String) ?? "todo"
            )
        }
    }
}
