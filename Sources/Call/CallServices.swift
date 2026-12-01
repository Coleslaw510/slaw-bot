import Foundation

/// Everything a call needs from the outside world, behind protocols so the
/// coordinator is testable without CallKit, a microphone or a network.
///
/// iOS implementations: `CallKitController` (system), `CallAudioSession`
/// (audio), `SpeechCapture` (listening) and `AppleSpeechSpeaker` (speaking).

@MainActor
protocol CallSystemReporting: AnyObject {
    /// Asks CallKit to start the outgoing call. Throws when it refuses.
    func startOutgoingCall(id: UUID, handle: String) async throws
    func reportConnected(id: UUID)
    func reportEnded(id: UUID)
    /// Ends the call through the system call UI (`CXEndCallAction`).
    func requestEnd(id: UUID)
    /// The app changed mute itself, so the system UI must follow.
    func reportMuted(id: UUID, muted: Bool) async
    /// Forgets the finished call so the next start gets a new UUID and a new
    /// transaction.
    func forgetFinishedCall()
}

@MainActor
protocol CallAudioSessioning: AnyObject {
    /// Applies the voice-chat category and mode. CallKit activates the session;
    /// this never calls `setActive`.
    func activateForCall() throws
    /// Restores the category that was live before the call.
    func restoreAfterCall()
    /// True when a headset is attached, so the route must not be forced.
    var hasExternalRoute: Bool { get }
    func preferSpeaker(_ speaker: Bool)
}

/// Capture and recognition, narrowed to one call turn.
@MainActor
protocol CallListening: AnyObject {
    /// Partial words, as they are recognized.
    var onTranscript: ((String) -> Void)? { get set }
    /// The recognizer's final text for this turn: a strong end-of-utterance
    /// signal in addition to the stability and silence timers.
    var onFinalTranscript: ((String) -> Void)? { get set }
    /// A phone call, Siri or a lost route stopped capture.
    var onInterrupted: (() -> Void)? { get set }
    /// The route changed (headphones, Bluetooth). Capture must restart on the
    /// new route, but the call itself carries on.
    var onRouteChanged: (() -> Void)? { get set }
    func startTurn() throws
    func stopTurn()
    func setMuted(_ muted: Bool)
    func endCall()
}

/// Speech output, narrowed so a barge-in is one call.
@MainActor
protocol CallSpeaking: AnyObject {
    var isSpeaking: Bool { get }
    func speak(_ text: String, then: @escaping () -> Void)
    func stop()
}

/// Sends one transcript to the talker.
protocol CallTranscribing: Sendable {
    func ask(_ text: String) async throws -> String
}

/// Permission gate, injected so tests do not touch the system prompts.
struct CallPermissionResult: Equatable {
    var microphoneGranted: Bool
    var speechGranted: Bool

    static let granted = CallPermissionResult(microphoneGranted: true, speechGranted: true)

    var denialReason: CallEndReason? {
        CallAudioPlan.canStart(
            microphoneGranted: microphoneGranted,
            speechGranted: speechGranted
        )
    }
}
