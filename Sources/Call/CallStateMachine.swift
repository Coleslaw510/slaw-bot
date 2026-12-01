import Foundation

/// The call's whole visible state as one value, so a screen can render it and a
/// test can assert it without touching CallKit or a microphone.
struct CallStateMachine: Equatable, Sendable {
    private(set) var callID: UUID?
    private(set) var phase: CallPhase = .inactive
    private(set) var startedAt: Date?
    private(set) var muted = false
    private(set) var endReason: CallEndReason?
    /// Utterances accepted this call, in order. Used for the transcript and
    /// for spotting an immediate repeat.
    private(set) var accepted: [String] = []
    /// The last accepted words and when they arrived. Only a repeat inside the
    /// window is dropped, so the user can still say "yes" twice in one call.
    private(set) var lastAccepted: String?
    private(set) var lastAcceptedAt: Date?
    static let repeatWindow: TimeInterval = 5

    var isActive: Bool { phase != .inactive && phase != .ended }
    var isConnected: Bool { phase.isConnected }
    var isCapturing: Bool { phase.isCapturing && !muted && isActive }

    /// CallKit gets a connected report only once the app is ready to talk.
    /// Before that the call is `connecting` and no audio is promised.
    mutating func begin(id: UUID, at now: Date) {
        callID = id
        startedAt = now
        endReason = nil
        muted = false
        accepted = []
        lastAccepted = nil
        lastAcceptedAt = nil
        phase = .connecting
    }

    mutating func connected(at now: Date) {
        guard isActive else { return }
        startedAt = startedAt ?? now
        phase = muted ? .muted : .listening
    }

    mutating func beginListening() {
        guard isActive else { return }
        phase = muted ? .muted : .listening
    }

    mutating func beginThinking() {
        guard isActive else { return }
        phase = .thinking
    }

    mutating func beginSpeaking() {
        guard isActive else { return }
        phase = .speaking
    }

    mutating func finishSpeaking() {
        guard isActive, phase == .speaking else { return }
        phase = muted ? .muted : .listening
    }

    /// Mute never ends the call. Returns true when the state changed, so the
    /// caller only talks to the microphone and to CallKit when needed.
    mutating func toggleMuted() -> Bool {
        guard isActive else { return false }
        muted.toggle()
        switch phase {
        case .listening, .muted:
            phase = muted ? .muted : .listening
        case .thinking, .speaking, .connecting, .inactive, .ended:
            // Keep the visible phase; mute still stops capture.
            break
        }
        return true
    }

    /// Accepts one transcript per utterance. Empty text, echo of Slaw's own
    /// reply and a repeat inside `repeatWindow` are rejected here, so no path
    /// can send the same words twice while a second "yes" much later still
    /// works.
    mutating func accept(_ text: String, at now: Date = Date(), minimumLength: Int = 2) -> String? {
        guard isActive else { return nil }
        let cleaned = UtteranceGate.clean(text)
        guard UtteranceGate.isRealSentence(cleaned, minimumLength: minimumLength) else { return nil }
        let key = UtteranceGate.normalise(cleaned)
        if let lastAccepted, UtteranceGate.normalise(lastAccepted) == key,
           let lastAcceptedAt, now.timeIntervalSince(lastAcceptedAt) < Self.repeatWindow {
            return nil
        }
        accepted.append(cleaned)
        lastAccepted = cleaned
        lastAcceptedAt = now
        phase = .thinking
        return cleaned
    }

    /// Ends the call once. A second `end` keeps the first reason, so a late
    /// failure cannot overwrite what the user saw.
    @discardableResult
    mutating func end(_ reason: CallEndReason) -> Bool {
        guard isActive else { return false }
        phase = .ended
        endReason = reason
        muted = false
        return true
    }

    /// Leaves the screen after the end reason was acknowledged.
    mutating func reset() {
        guard !isActive else { return }
        phase = .inactive
        callID = nil
        startedAt = nil
        endReason = nil
        muted = false
        accepted = []
        lastAccepted = nil
        lastAcceptedAt = nil
    }

    /// Drops the call id while keeping the end reason on screen. Used after a
    /// failed start, so no failed UUID can leak into the next call.
    mutating func clearCallID() {
        callID = nil
    }

    func elapsed(at now: Date) -> TimeInterval {
        guard let startedAt, isActive else { return 0 }
        return max(0, now.timeIntervalSince(startedAt))
    }

    /// "0:07", "12:03". Elapsed time uses the digits people expect on a phone.
    static func duration(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let minutes = total / 60
        let seconds = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
