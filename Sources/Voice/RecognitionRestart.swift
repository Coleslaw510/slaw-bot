import Foundation

/// Decides what a call-mode turn does when Apple's recognizer ends by itself.
///
/// Apple's task is one-shot: it finishes after a silence endpoint or a "no
/// speech detected" error. Call mode needs a new task for the same open turn,
/// otherwise the call sits on "Listening" with a dead recognizer. This type
/// keeps that decision pure, so it is testable without AVFoundation.
struct RecognitionRestart {
    /// A restart faster than this counts toward the hot-loop guard.
    static let loopWindow: TimeInterval = 0.25
    /// This many fast restarts in a row means the recognizer is not working.
    static let maxFastRestarts = 8

    enum Decision: Equatable {
        /// Start a new task on the same open turn. `dropOnDevice` clears the
        /// on-device requirement for the new request.
        case restart(dropOnDevice: Bool)
        /// Stop the turn: the recognizer keeps failing, so listening is a lie.
        case fail
    }

    /// Restarts in a row that happened too fast to be a normal silence.
    private(set) var fastRestarts = 0
    /// When the previous restart happened, used to spot a hot loop.
    private(set) var lastRestartAt: Date?
    /// True while the on-device model is preferred for a new request.
    private(set) var preferOnDevice = true

    /// Starts a fresh turn. The on-device model is tried again first.
    mutating func beginTurn() {
        fastRestarts = 0
        lastRestartAt = nil
        preferOnDevice = true
    }

    /// Words arrived in this task, so the recognizer works; clear the loop
    /// counter. A long quiet call therefore never trips the guard.
    mutating func heardWords() {
        fastRestarts = 0
    }

    /// One recognizer ending, with or without words.
    mutating func next(heard: Bool, failed: Bool, at now: Date) -> Decision {
        let gap = lastRestartAt.map { now.timeIntervalSince($0) } ?? .infinity
        lastRestartAt = now
        fastRestarts = gap < Self.loopWindow ? fastRestarts + 1 : 0

        var dropOnDevice = false
        if !heard, failed, preferOnDevice {
            // On-device recognition failed before any word. Retry through the
            // service recognizer rather than idling on a broken local model.
            preferOnDevice = false
            dropOnDevice = true
        }
        if fastRestarts >= Self.maxFastRestarts {
            return .fail
        }
        return .restart(dropOnDevice: dropOnDevice)
    }
}
