import Foundation

/// Decides when something heard while Slaw is talking is really the user
/// interrupting, and not Slaw's own voice coming back through the microphone.
///
/// CallKit's `voiceChat` mode cancels most echo. What is left is caught here:
/// the reply Slaw is speaking is remembered, so a repeat of it is ignored. A
/// short delay keeps the tail of the previous turn from stopping a fresh reply.
struct BargeInDetector {
    /// Ignore everything for this long after speech starts.
    var armDelay: TimeInterval = 0.8
    /// The partial text must hold still this long before it counts.
    var stabilityWindow: TimeInterval = 0.55
    /// Shortest interruption worth stopping a reply for.
    var minimumLength = 3
    /// How much of the reply can overlap an interruption before it is echo.
    var echoOverlap = 0.6

    /// Words that always count as an interruption, even when they also appear
    /// in the reply ("stop", "wait" and similar).
    static let stopWords: Set<String> = [
        "stop", "wait", "no", "hold", "enough", "cancel", "pause", "quiet", "hush", "shush"
    ]

    private var startedAt: Date?
    private var replyKeys: [String] = []
    private var latest = ""
    private var latestAt: Date?

    /// Remembers what is being spoken. Nothing counts until `armDelay` passes.
    mutating func begin(reply: String, at now: Date) {
        startedAt = now
        replyKeys = Self.keys(reply)
        latest = ""
        latestAt = nil
    }

    mutating func stop() {
        startedAt = nil
        replyKeys = []
        latest = ""
        latestAt = nil
    }

    /// Feeds one recognizer update. A final result counts at once; a partial
    /// must hold still first, so a burst of echo cannot barge in.
    mutating func update(_ text: String, isFinal: Bool = false, at now: Date) {
        let cleaned = UtteranceGate.clean(text)
        if cleaned != latest {
            latest = cleaned
            latestAt = now
        }
        if isFinal, latestAt != nil {
            latestAt = now.addingTimeInterval(-stabilityWindow)
        }
    }

    /// The interruption text, or nil when the user is not interrupting.
    func interruption(at now: Date) -> String? {
        guard let startedAt, now.timeIntervalSince(startedAt) >= armDelay else { return nil }
        guard let latestAt, now.timeIntervalSince(latestAt) >= stabilityWindow else { return nil }
        guard UtteranceGate.isRealSentence(latest, minimumLength: minimumLength) else { return nil }
        if isStopWord(latest) { return latest }
        guard !isEcho(latest) else { return nil }
        return latest
    }

    /// True when the text is mostly a repeat of what Slaw is saying.
    func isEcho(_ text: String) -> Bool {
        let words = Self.keys(text)
        guard !words.isEmpty, !replyKeys.isEmpty else { return false }
        let reply = replyKeys.joined(separator: " ")
        if reply.contains(words.joined(separator: " ")) { return true }
        let shared = words.filter { replyKeys.contains($0) }.count
        return Double(shared) / Double(words.count) >= echoOverlap
    }

    private func isStopWord(_ text: String) -> Bool {
        let words = Set(Self.keys(text))
        return !words.isDisjoint(with: Self.stopWords)
    }

    /// Lowercase alphanumeric words, the same normalisation the gate uses.
    static func keys(_ text: String) -> [String] {
        UtteranceGate.normalise(text).split(separator: " ").map(String.init)
    }
}
