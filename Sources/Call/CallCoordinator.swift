import Foundation

/// Drives one hands-free call: permissions, CallKit, audio setup, listen,
/// transcribe, send, speak, listen again. The turn steps live in
/// `CallCoordinator+Turn.swift` so both files stay short.
///
/// It owns no UI and no Apple framework type, so the loop is testable with
/// fakes. The call uses the existing talker `/chat` path; it is not a second
/// conversation protocol, only a different way to trigger and play a turn.
@MainActor
final class CallCoordinator {
    /// The single visible state for the call screen. Reads are public; the
    /// turn file mutates it, so the setter is internal.
    var state = CallStateMachine() {
        didSet { onChange?() }
    }
    var onChange: (() -> Void)?
    /// One finished turn, so the chat transcript shows both lines.
    var onTurn: ((String, String) -> Void)?
    /// A transcript that could not be sent, so it is not lost.
    var onUnsentTranscript: ((String) -> Void)?

    let system: CallSystemReporting
    let audio: CallAudioSessioning
    let listener: CallListening
    let speaker: CallSpeaking
    /// Reassigned by the screen once it knows the server address.
    var talker: () -> CallTranscribing?
    let permissions: () async -> CallPermissionResult
    let now: () -> Date

    /// Rules that end an utterance.
    var gateRules = UtteranceGate()
    /// Tick interval while listening.
    var tickInterval: TimeInterval = 0.2

    var gate = UtteranceGate()
    /// Barge-in rules while a reply plays.
    var bargeDetector = BargeInDetector()
    /// True while capture runs only to hear an interruption.
    var bargeWatching = false
    var tickTask: Task<Void, Never>?
    var sendTask: Task<Void, Never>?
    /// Bumped on every start and every end, so a late async step is dropped.
    var generation = 0
    /// Why the app asked CallKit to end, so its callback keeps that reason.
    var pendingEndReason: CallEndReason?

    init(
        system: CallSystemReporting,
        audio: CallAudioSessioning,
        listener: CallListening,
        speaker: CallSpeaking,
        talker: @escaping () -> CallTranscribing?,
        permissions: @escaping () async -> CallPermissionResult,
        now: @escaping () -> Date = { Date() }
    ) {
        self.system = system
        self.audio = audio
        self.listener = listener
        self.speaker = speaker
        self.talker = talker
        self.permissions = permissions
        self.now = now
        listener.onTranscript = { [weak self] text in self?.heard(text, isFinal: false) }
        listener.onFinalTranscript = { [weak self] text in self?.heard(text, isFinal: true) }
        listener.onInterrupted = { [weak self] in self?.listeningInterrupted() }
        listener.onRouteChanged = { [weak self] in self?.routeChanged() }
    }

    // MARK: - Start

    /// Starts an outgoing call. Returns false when a permission or CallKit
    /// stops it, so the screen shows the reason instead of a dead call.
    ///
    /// Every start gets a fresh UUID. A second tap while a start is in flight
    /// is ignored by the state guard, and CallKit itself refuses a repeat UUID,
    /// so the app never asks for the same transaction twice.
    @discardableResult
    func start() async -> Bool {
        guard !state.isActive else { return false }
        let id = UUID()
        generation += 1
        let run = generation
        state.begin(id: id, at: now())

        let allowed = await permissions()
        guard run == generation, state.isActive else { return false }
        if let denial = allowed.denialReason {
            end(denial)
            return false
        }

        do {
            try await system.startOutgoingCall(id: id, handle: "Slaw Bot")
        } catch {
            guard run == generation else { return false }
            // CallKit refused the call, so no audio was ever granted. Release
            // everything and show the reason; the session keeps no call id.
            end(.audioFailure(error.localizedDescription))
            return false
        }
        return true
    }

    /// CallKit reports the session live. The category is applied here, never
    /// before, because CallKit owns activation. Capture starts next, and only
    /// when capture is actually running does the app tell CallKit the call is
    /// connected. A failure anywhere tears the call down instead of promising
    /// audio that is not there.
    ///
    /// CallKit can activate the session again after a route change. Only the
    /// first activation may connect the call; a later one during a reply must
    /// not reset the turn back to listening.
    func audioDidActivate() {
        guard state.isActive, state.phase == .connecting else { return }
        do {
            try audio.activateForCall()
        } catch {
            end(.audioFailure(error.localizedDescription))
            return
        }
        audio.preferSpeaker(
            CallAudioPlan.prefersSpeaker(hasExternalRoute: audio.hasExternalRoute)
        )
        // Start the first listening turn before reporting connected. If capture
        // cannot start, `beginListening` ends the call and no connected report
        // is sent.
        beginListening()
        // A capture failure ends the call above, so nothing is reported as
        // connected. A muted start stays connected without capture, which is
        // what the mute control promises.
        guard state.isActive, let id = state.callID else { return }
        if state.phase == .connecting { state.connected(at: now()) }
        system.reportConnected(id: id)
    }

    /// CallKit took the session away. A call with no audio must not stay up.
    func audioDidDeactivate() {
        guard state.isActive else { return }
        end(.interrupted)
    }

    /// The mute control in the system call UI.
    func systemMuted(_ muted: Bool) {
        guard state.isActive, state.muted != muted else { return }
        applyMute(muted, notifySystem: false)
    }

    // MARK: - Mute

    /// Mute never ends the call. Capture and any speech in flight stop, and
    /// CallKit follows so both UIs agree.
    func toggleMute() {
        guard state.isActive else { return }
        applyMute(!state.muted, notifySystem: true)
    }

    func applyMute(_ muted: Bool, notifySystem: Bool) {
        // Read before the toggle, which turns `.muted` back into `.listening`.
        let resumeListening = state.phase == .muted && !muted
        guard state.toggleMuted() else { return }
        if muted {
            // Stop the reply and the barge-in watch, then show "Muted" rather
            // than a "Speaking" phase with no audio.
            bargeWatching = false
            bargeDetector.stop()
            speaker.stop()
            stopTicker()
            listener.stopTurn()
            if state.phase == .speaking { state.finishSpeaking() }
            listener.setMuted(true)
        } else {
            listener.setMuted(false)
            // Only a call that was idle resumes listening. Muting during
            // thinking leaves capture to the reply, and a call that never
            // connected must not look connected before CallKit says so.
            if resumeListening {
                beginListening()
            }
        }
        guard notifySystem, let id = state.callID else { return }
        Task { [system] in await system.reportMuted(id: id, muted: muted) }
    }
}
