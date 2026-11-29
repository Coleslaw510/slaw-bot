import Foundation

struct PlanStep: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    let notes: String
    let status: String

    var isDone: Bool { status == "done" }
    var isCurrent: Bool { status == "in_progress" }
}

/// What the agent is doing right now, derived from OpenHands events.
/// `thought` is the model's own "about to" line. `headline` is the current
/// action summary. `steps` is the latest task-tracker plan.
struct AgentActivity: Equatable, Codable {
    enum Phase: String, Codable, Equatable {
        case idle
        case planning
        case working
        case waiting
        case error
    }

    var phase: Phase
    var headline: String
    var detail: String
    var thought: String
    var steps: [PlanStep]
    var updatedAt: Date

    var showsCard: Bool { phase != .idle }
    var isLive: Bool {
        switch phase {
        case .planning, .working, .waiting: return true
        case .idle, .error: return false
        }
    }

    var statusLine: String {
        let raw: String
        switch phase {
        case .idle:
            raw = ""
        case .planning:
            raw = thought.isEmpty ? headline : thought
        case .working, .waiting, .error:
            raw = headline
        }
        let line = raw.isEmpty ? defaultLine : raw
        return Self.clip(line, limit: 90)
    }

    private var defaultLine: String {
        switch phase {
        case .planning: return "Planning the next step"
        case .working: return "Working"
        case .waiting: return "Waiting for confirmation"
        case .error: return "Something went wrong"
        case .idle: return ""
        }
    }

    static let idle = AgentActivity(
        phase: .idle,
        headline: "",
        detail: "",
        thought: "",
        steps: [],
        updatedAt: .distantPast
    )

    static func clip(_ text: String, limit: Int) -> String {
        let oneLine = text
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard oneLine.count > limit else { return oneLine }
        return String(oneLine.prefix(limit - 1)) + "…"
    }
}

enum AgentActivityBuilder {
    static func build(
        events: [RawEvent],
        executionStatus: String?,
        hasPending: Bool
    ) -> AgentActivity {
        let steps = events.last(where: { !$0.steps.isEmpty })?.steps ?? []
        let newest = events.map(\.timestamp).max()
        let updatedAt = hasPending ? max(newest ?? .distantPast, Date()) : (newest ?? .distantPast)
        let status = (executionStatus ?? "").lowercased()
        let executing = hasPending || status == "running" || status == "waiting_for_confirmation"
        let action = events.last(where: { $0.isAction && !$0.isMessageAction })
        let unfinished = action.map { !hasObservation(for: $0, in: events) } ?? false

        if !executing {
            return finished(status: status, events: events, steps: steps, updatedAt: updatedAt)
        }
        if status == "waiting_for_confirmation" {
            return AgentActivity(
                phase: .waiting,
                headline: headline(action) ?? "Waiting for confirmation",
                detail: detail(action),
                thought: freshThought(action),
                steps: steps,
                updatedAt: updatedAt
            )
        }
        if unfinished {
            return AgentActivity(
                phase: .working,
                headline: headline(action) ?? currentStep(steps) ?? "Working",
                detail: detail(action),
                thought: freshThought(action),
                steps: steps,
                updatedAt: updatedAt
            )
        }
        return AgentActivity(
            phase: .planning,
            headline: currentStep(steps) ?? "Planning the next step",
            detail: "",
            thought: "",
            steps: steps,
            updatedAt: updatedAt
        )
    }

    private static func finished(
        status: String,
        events: [RawEvent],
        steps: [PlanStep],
        updatedAt: Date
    ) -> AgentActivity {
        let failed = status == "error" || status == "stuck"
        if failed, let text = events.last(where: { $0.errorText != nil })?.errorText {
            return AgentActivity(
                phase: .error,
                headline: AgentActivity.clip(text, limit: 160),
                detail: "",
                thought: "",
                steps: steps,
                updatedAt: updatedAt
            )
        }
        return AgentActivity(
            phase: .idle,
            headline: "",
            detail: "",
            thought: "",
            steps: [],
            updatedAt: updatedAt
        )
    }

    private static func hasObservation(for action: RawEvent, in events: [RawEvent]) -> Bool {
        events.contains { event in
            guard event.isObservation, event.timestamp >= action.timestamp else { return false }
            if let call = action.toolCallId, event.toolCallId == call || event.actionId == call {
                return true
            }
            return event.actionId == action.id
        }
    }

    private static func headline(_ event: RawEvent?) -> String? {
        guard let event else { return nil }
        if let summary = event.summary?.trimmed, !summary.isEmpty { return summary }
        if let name = event.toolName?.trimmed, !name.isEmpty { return name }
        return nil
    }

    private static func detail(_ event: RawEvent?) -> String {
        guard let detail = event?.detail?.trimmed, !detail.isEmpty else { return "" }
        if detail == event?.thought || detail == event?.summary { return "" }
        return AgentActivity.clip(detail, limit: 180)
    }

    private static func freshThought(_ event: RawEvent?) -> String {
        event?.thought?.trimmed ?? ""
    }

    private static func currentStep(_ steps: [PlanStep]) -> String? {
        if let current = steps.first(where: \.isCurrent) { return current.title }
        return nil
    }
}
