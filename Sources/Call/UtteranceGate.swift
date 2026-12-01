import Foundation

/// Turns recognizer output into exactly one submitted transcript per utterance.
///
/// Three signals end an utterance:
/// 1. the recognizer marks the result final,
/// 2. partial results stop changing for a short window, or
/// 3. a silence timeout passes with no new audio-driven update.
///
/// It also drops empty text, text Slaw has just spoken (echo), and a repeat of
/// the utterance it already submitted. `now` is passed in so the whole thing is
/// testable without real timers.
struct UtteranceGate {
    enum Action: Equatable {
        case submit(String)
    }

    /// Partial text must be stable this long before it counts as an ending.
    var stabilityWindow: TimeInterval = 0.45
    /// No partial update for this long also ends the utterance.
    var silenceTimeout: TimeInterval = 0.9
    /// Shortest real utterance, after trimming, that may be sent.
    var minimumLength = 2
    /// How long a submitted or spoken line is remembered for echo and repeat
    /// filtering.
    var memoryWindow: TimeInterval = 8

    private var latest = ""
    private var latestChangedAt: Date?
    private var startedAt: Date?
    private var submittedAt: Date?
    private var lastSubmitted = ""
    private var spoken: [SpokenLine] = []

    private struct SpokenLine {
        let text: String
        let at: Date
    }
    /// True once this utterance produced a submission; a late final result must
    /// not send a second copy.
    private(set) var didSubmitThisTurn = false

    var transcript: String { latest }

    /// Starts a fresh turn. Spoken text and the last submission are kept, so a
    /// reply that leaks into the microphone is still filtered.
    mutating func begin(at now: Date) {
        latest = ""
        latestChangedAt = nil
        startedAt = now
        didSubmitThisTurn = false
    }

    /// Copies tuning only. Memory of what was spoken and submitted survives, so
    /// a new turn can still reject the previous reply's echo.
    mutating func applyRules(_ rules: UtteranceGate) {
        stabilityWindow = rules.stabilityWindow
        silenceTimeout = rules.silenceTimeout
        minimumLength = rules.minimumLength
        memoryWindow = rules.memoryWindow
    }

    /// A partial or final result from the recognizer.
    mutating func update(_ text: String, isFinal: Bool, at now: Date) -> [Action] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != latest {
            latest = trimmed
            latestChangedAt = now
        }
        if startedAt == nil { startedAt = now }

        if isFinal || isStable(at: now) {
            return submit(now: now)
        }
        return []
    }

    /// Called on a timer tick while listening.
    mutating func tick(at now: Date) -> [Action] {
        guard !didSubmitThisTurn else { return [] }
        if isStable(at: now) || isSilent(at: now) {
            return submit(now: now)
        }
        return []
    }

    /// Remembers what Slaw is about to say, so the recognizer picking it up
    /// from the speaker never becomes a new user utterance.
    mutating func rememberSpoken(_ text: String, at now: Date) {
        let normalised = Self.normalise(text)
        guard !normalised.isEmpty else { return }
        spoken.append(SpokenLine(text: normalised, at: now))
        prune(at: now)
    }

    /// True when the text is only Slaw's own reply coming back through the mic.
    func isEcho(_ text: String, at now: Date) -> Bool {
        let normalised = Self.normalise(text)
        guard !normalised.isEmpty else { return false }
        return spoken.contains { entry in
            now.timeIntervalSince(entry.at) <= memoryWindow
                && (entry.text.contains(normalised) || normalised.contains(entry.text))
        }
    }

    private mutating func submit(now: Date) -> [Action] {
        guard !didSubmitThisTurn else { return [] }
        let text = Self.clean(latest)
        guard Self.isRealSentence(text, minimumLength: minimumLength) else {
            // Near-empty: say nothing and keep listening.
            latest = ""
            latestChangedAt = now
            return []
        }
        if isEcho(text, at: now) { return [] }
        if Self.normalise(text) == Self.normalise(lastSubmitted),
           let submittedAt, now.timeIntervalSince(submittedAt) <= memoryWindow {
            return []
        }
        didSubmitThisTurn = true
        lastSubmitted = text
        submittedAt = now
        latest = text
        return [.submit(text)]
    }

    private func isStable(at now: Date) -> Bool {
        guard let latestChangedAt, !latest.isEmpty else { return false }
        return now.timeIntervalSince(latestChangedAt) >= stabilityWindow
    }

    private func isSilent(at now: Date) -> Bool {
        guard let latestChangedAt, !latest.isEmpty else { return false }
        return now.timeIntervalSince(latestChangedAt) >= silenceTimeout
    }

    private mutating func prune(at now: Date) {
        spoken.removeAll { now.timeIntervalSince($0.at) > memoryWindow }
    }

    /// Keeps letters, digits and inner punctuation; collapses whitespace.
    static func clean(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\n", with: " ")
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A real sentence has at least one letter or digit and enough characters.
    static func isRealSentence(_ text: String, minimumLength: Int = 2) -> Bool {
        let cleaned = clean(text)
        guard cleaned.count >= minimumLength else { return false }
        return cleaned.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    static func normalise(_ text: String) -> String {
        let cleaned = clean(text).lowercased()
        let kept = cleaned.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == " "
        }
        return String(String.UnicodeScalarView(kept))
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }
}
