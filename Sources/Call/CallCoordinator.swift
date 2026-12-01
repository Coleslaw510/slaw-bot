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
    @discardableResult
    func start() async -> Bool {
        guard !state.isActive else { return false }
        let id = UUID()
        generation += 1
        let run = generation
        state.begin(id: id, at: now())

        let allowed = await permissions()
        guard run == generation else { return false }
        if let denial = allowed.denialReason {
            end(denial)
            return false
        }

        do {
            try await system.startOutgoingCall(id: id, handle: "Slaw Bot")
        } catch {
            guard run == generation else { return false }
            end(.audioFailure(error.localizedDescription))
            return false
        }
        return true
    }

    /// CallKit reports the session live. Capture starts here, and only after
    /// this does the app tell CallKit the call is connected.
    ///
    /// CallKit can activate the session again after a route change. Only the
    /// first activation may connect the call; a later one during a reply must
    /// not reset the turn back to listening.
    func audioDidActivate() {
        guard state.isActive, state.phase == .connecting, let id = state.callID else { return }
        do {
            try audio.activateForCall()
        } catch {
            end(.audioFailure(error.localizedDescription))
            return
        }
        audio.preferSpeaker(
            CallAudioPlan.prefersSpeaker(hasExternalRoute: audio.hasExternalRoute)
        )
        state.connected(at: now())
        system.reportConnected(id: id)
        beginListening()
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

    // MARK: - End

    /// End from the call screen or the system call UI. The call UI is told
    /// first so the system call goes away, then teardown runs here.
    func hangUp() {
        guard state.isActive, let id = state.callID else { return }
        pendingEndReason = .userHangUp
        system.requestEnd(id: id)
        finish(.userHangUp, notifySystem: false)
    }

    /// The user tapped End in the system call UI, or CallKit reset. Without a
    /// reason of our own the system is the one that ended the call.
    func systemEndedCall() {
        let reason = pendingEndReason ?? .systemEnded
        pendingEndReason = nil
        finish(reason, notifySystem: false)
    }

    /// Ends once, from a failure or a direct call. Late callbacks are ignored
    /// because the state machine keeps the first reason.
    func end(_ reason: CallEndReason) {
        finish(reason, notifySystem: true)
    }

    private func finish(_ reason: CallEndReason, notifySystem: Bool) {
        guard state.end(reason) else { return }
        // The reason has been applied; a later call must not inherit it.
        pendingEndReason = nil
        generation += 1
        stopTicker()
        sendTask?.cancel()
        sendTask = nil
        let id = state.callID
        bargeWatching = false
        bargeDetector.stop()
        listener.endCall()
        speaker.stop()
        audio.restoreAfterCall()
        // A hang-up already left through `CXEndCallAction`; only a failure
        // needs the direct end report.
        if notifySystem, let id { system.reportEnded(id: id) }
    }

    /// Clears a finished call so the screen returns to idle.
    func reset() {
        state.reset()
    }

    /// Ends the call, but keeps the user's words for the draft box first.
    func keepTranscript(_ text: String, reason: CallEndReason) {
        onUnsentTranscript?(text)
        end(reason)
    }

    func startTicker() {
        stopTicker()
        let interval = tickInterval
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    func stopTicker() {
        tickTask?.cancel()
        tickTask = nil
    }

    /// `VoiceError` and `TalkerError` are `LocalizedError`, so this reads as the
    /// sentence the user should see.
    func message(for error: Error) -> String {
        error.localizedDescription
    }
}
