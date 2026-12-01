import Foundation
import Observation

/// The chat screen's handle on one call. It builds the real iOS adapters once,
/// forwards their events to `CallCoordinator`, and republishes the visible
/// state so SwiftUI can render it.
///
/// Everything that touches CallKit, the audio session or Apple speech lives in
/// the adapter files. This type only wires them together and mirrors state.
@MainActor
@Observable
final class CallSession {
    private(set) var state = CallStateMachine()
    /// A transcript that could not be sent, handed back to the composer.
    private(set) var unsentTranscript: String?
    /// Live words while listening, so the call screen can show them.
    private(set) var liveTranscript = ""

    /// The transcript and reply for the chat timeline.
    var onTurn: (@MainActor (String, String) -> Void)?
    /// Builds the talker client from the current server address.
    var makeClient: @MainActor () -> TalkerClient? = { nil }

    let coordinator: CallCoordinator
    private let kit: CallKitController?
    private let speakerAdapter: CallSpeechSpeaker?

    /// Real construction. The adapters are created once so a call reuses the
    /// same CallKit provider, microphone stack and synthesizer.
    convenience init() {
        let kit = CallKitController()
        let speaker = CallSpeechSpeaker()
        speaker.apply(preference: VoicePreference())
        self.init(
            system: kit,
            audio: CallAudioSession(),
            listener: CallSpeechListener(),
            speaker: speaker,
            kit: kit,
            speakerAdapter: speaker
        )
    }

    /// Injectable construction for previews and tests.
    init(
        system: CallSystemReporting,
        audio: CallAudioSessioning,
        listener: CallListening,
        speaker: CallSpeaking,
        kit: CallKitController? = nil,
        speakerAdapter: CallSpeechSpeaker? = nil,
        permissions: @escaping () async -> CallPermissionResult = {
            await CallSession.askPermissions()
        }
    ) {
        self.kit = kit
        self.speakerAdapter = speakerAdapter
        self.coordinator = CallCoordinator(
            system: system,
            audio: audio,
            listener: listener,
            speaker: speaker,
            talker: { nil },
            permissions: permissions
        )
        coordinator.talker = { [weak self] in
            guard let client = self?.makeClient() else { return nil }
            return TalkerCallClient(client: client)
        }
        wire()
    }

    private func wire() {
        coordinator.onChange = { [weak self] in self?.sync() }
        coordinator.onTurn = { [weak self] prompt, reply in self?.onTurn?(prompt, reply) }
        coordinator.onUnsentTranscript = { [weak self] text in self?.unsentTranscript = text }
        kit?.onAudioActivated = { [weak self] in self?.coordinator.audioDidActivate() }
        kit?.onAudioDeactivated = { [weak self] in self?.coordinator.audioDidDeactivate() }
        kit?.onInterrupted = { [weak self] in self?.coordinator.audioDidDeactivate() }
        kit?.onEndedBySystem = { [weak self] in self?.coordinator.systemEndedCall() }
        kit?.onMutedBySystem = { [weak self] muted in self?.coordinator.systemMuted(muted) }
        kit?.onStartFailed = { [weak self] detail in
            self?.coordinator.end(.audioFailure(detail))
        }
    }

    private func sync() {
        state = coordinator.state
        liveTranscript = coordinator.state.phase == .listening ? coordinator.gate.transcript : ""
    }

    /// Starts a call. False means the screen shows the end reason.
    @discardableResult
    func start() async -> Bool {
        unsentTranscript = nil
        liveTranscript = ""
        speakerAdapter?.apply(preference: VoicePreference())
        let started = await coordinator.start()
        sync()
        return started
    }

    func hangUp() {
        coordinator.hangUp()
        sync()
    }

    func toggleMute() {
        coordinator.toggleMute()
        sync()
    }

    /// The user tapped the call avatar to interrupt a reply.
    func bargeIn() {
        coordinator.bargeIn()
        sync()
    }

    /// Starts a fresh call after a failure the user can fix, such as an
    /// unreachable talker or a refused transaction. Teardown releases the old
    /// CallKit ids first, so this call gets a brand-new UUID and a brand-new
    /// transaction rather than reusing the failed one.
    @discardableResult
    func retry() async -> Bool {
        teardown(.userHangUp)
        return await start()
    }

    /// Ends and clears, so the call screen returns to idle. Called on disappear
    /// and when the app leaves the foreground. Releases CallKit ids and the
    /// audio session, so a later call starts from a clean slate.
    func teardown(_ reason: CallEndReason) {
        if coordinator.state.isActive { coordinator.end(reason) }
        coordinator.reset()
        // Forget the call in CallKit too, so the next start cannot be refused
        // as a duplicate UUID.
        coordinator.system.forgetFinishedCall()
        sync()
    }

    func takeUnsentTranscript() -> String? {
        let text = unsentTranscript
        unsentTranscript = nil
        return text
    }

    static func askPermissions() async -> CallPermissionResult {
        let microphone = await VoicePermission.microphoneGranted()
        guard microphone else {
            return CallPermissionResult(microphoneGranted: false, speechGranted: false)
        }
        let speech = await VoicePermission.speechGranted()
        return CallPermissionResult(microphoneGranted: true, speechGranted: speech)
    }
}
