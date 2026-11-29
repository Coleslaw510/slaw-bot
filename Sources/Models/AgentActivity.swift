import Foundation

struct PlanStep: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    let notes: String
    let status: String

    var isDone: Bool { status == "done" }
    var isCurrent: Bool { status == "in_progress" }
}

/// One plain-English status line for the step in flight. Empty once that
/// step has finished, the run has gone quiet, or the server says it stopped.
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
        case .idle, .error:
            raw = ""
        case .planning, .working, .waiting:
            raw = headline
        }
        return Self.clip(raw, limit: 90)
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
    private static let terminal: Set<String> = [
        "finished", "idle", "error", "stuck", "paused", "stopped", "deleting", "cancelled"
    ]

    static func build(
        events: [RawEvent],
        executionStatus: String?,
        hasPending: Bool,
        now: Date = Date(),
        lastSignal: Date = .distantPast
    ) -> AgentActivity {
        let status = (executionStatus ?? "").lowercased()
        let steps = events.last(where: { !$0.steps.isEmpty })?.steps ?? []
        let newest = events.map(\.timestamp).max()
        if !hasPending && terminal.contains(status) {
            return .idle
        }
        if status == "waiting_for_confirmation" {
            return AgentActivity(
                phase: .waiting,
                headline: "Waiting for you to confirm",
                detail: "",
                thought: "",
                steps: [],
                updatedAt: newest ?? now
            )
        }

        let action = events.last(where: { $0.isAction && !$0.isMessageAction })
        let inFlight = action.map { !isComplete($0, in: events) } ?? false
        let actionAge = action.map { now.timeIntervalSince($0.timestamp) } ?? PlainStatus.quietSeconds
        let signalAge = lastSignal > .distantPast ? now.timeIntervalSince(lastSignal) : actionAge
        let quiet = min(actionAge, signalAge)

        if hasPending && !inFlight {
            return AgentActivity(
                phase: .planning,
                headline: "Working on your message",
                detail: "",
                thought: "",
                steps: [],
                updatedAt: now
            )
        }

        guard inFlight, quiet < PlainStatus.quietSeconds else { return .idle }
        return AgentActivity(
            phase: .working,
            headline: PlainStatus.liveLine(action: action, steps: steps),
            detail: "",
            thought: "",
            steps: [],
            updatedAt: action?.timestamp ?? now
        )
    }

    /// A step is over when a later result exists, the payload already is a
    /// result, or any newer action has started. A missing observation id
    /// must not keep the previous step on screen.
    private static func isComplete(_ action: RawEvent, in events: [RawEvent]) -> Bool {
        if PlainStatus.alreadyFinished(action) { return true }
        return events.contains { event in
            guard event.id != action.id, event.timestamp >= action.timestamp else { return false }
            if event.isObservation { return true }
            if event.isMessage && event.role != "user" { return true }
            if event.isFinishAction || event.errorText != nil { return true }
            if event.isAction && !event.isMessageAction { return true }
            return false
        }
    }
}
