import Foundation

/// Turns an agent event into one short sentence a person can read.
/// Technical payloads are dropped instead of shown.
enum PlainStatus {
    /// How long a step can sit with no new event before the progress line goes away.
    /// A missed completion event must not leave a timer running.
    static let quietSeconds: TimeInterval = 20

    static func isCanned(_ line: String) -> Bool {
        canned.contains(line)
    }

    private static let canned: Set<String> = [
        "Working on it",
        "Working on your message",
        "Looking at the site",
        "Running a check",
        "Editing the project",
        "Updating the plan",
        "Thinking it through",
        "Chipping away",
        "Still on it",
        "Working through this"
    ]

    static func sentence(from raw: String?) -> String? {
        guard let raw else { return nil }
        let line = raw
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmed }
            .first { !$0.isEmpty }
        guard let line else { return nil }
        guard line.count >= 8, line.count <= 90 else { return nil }
        let words = line.split(separator: " ")
        guard words.count >= 2, words.count <= 14 else { return nil }
        guard isPlain(line) else { return nil }
        return line
    }

    /// One stable line for the kind of work, or a plain thought when the
    /// agent actually said what it is about to do. Per-tool summaries such as
    /// "Open site on container port 8011" are not used; they read like a log.
    static func liveLine(action: RawEvent?, steps: [PlanStep]) -> String {
        if let thought = sentence(from: action?.thought) { return thought }
        if let title = steps.first(where: \.isCurrent).flatMap({ sentence(from: $0.title) }) {
            return title
        }
        return kindLine(action) ?? "Working on it"
    }

    static func kindLine(_ event: RawEvent?) -> String? {
        let kind = "\(event?.toolKind ?? "") \(event?.toolName ?? "")".lowercased()
        if kind.contains("browser") || kind.contains("browse") { return "Looking at the site" }
        if kind.contains("terminal") || kind.contains("bash") || kind.contains("shell") || kind.contains("cmd") {
            return "Running a check"
        }
        if kind.contains("file") || kind.contains("editor") || kind.contains("strreplace") {
            return "Editing the project"
        }
        if kind.contains("task") || kind.contains("plan") { return "Updating the plan" }
        if kind.contains("think") { return "Thinking it through" }
        return nil
    }

    /// The event already carries a result, so it is not "about to happen".
    static func alreadyFinished(_ event: RawEvent) -> Bool {
        if event.failed || event.errorText != nil || event.output != nil { return true }
        let blob = "\(event.detail ?? "")\n\(event.thought ?? "")".lowercased()
        let markers = [
            "<url>", "<content>", "</", "connection refused", "traceback",
            "different host", "errno", "exception", "stack"
        ]
        return markers.contains { blob.contains($0) }
    }

    private static func isPlain(_ text: String) -> Bool {
        let lower = text.lowercased()
        let banned = [
            "http", "localhost", "127.0.0.1", "://", "<", ">", "{", "}", "`",
            "traceback", "exception", "errno", "container", "port",
            "/workspace", ".py", ".swift", ".ts", ".js", ".html", ".xml",
            "refused", "stack", "null", "undefined"
        ]
        if banned.contains(where: { lower.contains($0) }) { return false }
        if text.contains(where: \.isNumber) { return false }
        return true
    }
}
