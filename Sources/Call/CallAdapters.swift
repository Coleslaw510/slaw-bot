import Foundation
import AVFoundation

/// Bridges the real iOS pieces to the call protocols, so `CallCoordinator`
/// stays free of CallKit and AVFoundation.
///
/// The listening adapter reuses the existing `SpeechCapture`; the speaking
/// adapter reuses `AppleSpeechSpeaker`; the system adapter is
/// `CallKitController`.

extension CallKitController: CallSystemReporting {
    func startOutgoingCall(id: UUID, handle: String) async throws {
        try await start(id: id)
    }

    func reportEnded(id: UUID) {
        abandon(id: id)
    }

    func requestEnd(id: UUID) {
        Task { await end(id: id) }
    }
}

/// One call turn on top of `SpeechCapture`.
///
/// Call mode uses the same Apple recognizer as push-to-talk. The audio session
/// belongs to CallKit here, so `SpeechCapture` is told not to touch it.
@MainActor
final class CallSpeechListener: CallListening {
    var onTranscript: ((String) -> Void)?
    var onFinalTranscript: ((String) -> Void)?
    var onInterrupted: (() -> Void)?
    var onRouteChanged: (() -> Void)?

    private let capture: SpeechCapture
    private var wantsCapture = false

    /// The default argument cannot build a main-actor type, so the capture is
    /// made inside the initializer.
    init(capture: SpeechCapture? = nil) {
        let capture = capture ?? SpeechCapture()
        self.capture = capture
        capture.onTranscript = { [weak self] text in self?.onTranscript?(text) }
        capture.onFinalTranscript = { [weak self] text in
            guard let self, self.wantsCapture else { return }
            self.onFinalTranscript?(text)
        }
        capture.onInterrupted = { [weak self] in
            guard let self, self.wantsCapture else { return }
            self.onInterrupted?()
        }
        capture.onRouteChanged = { [weak self] in
            guard let self, self.wantsCapture else { return }
            self.onRouteChanged?()
        }
    }

    func startTurn() throws {
        wantsCapture = true
        try capture.start(callMode: true)
    }

    /// Ends the turn and keeps the recognizer alive for the final result.
    func stopTurn() {
        wantsCapture = false
        capture.endTurn()
    }

    func setMuted(_ muted: Bool) {
        capture.setMuted(muted)
    }

    func endCall() {
        wantsCapture = false
        capture.cancel()
    }
}

/// One reply on top of `AppleSpeechSpeaker`. The speaker does not touch the
/// audio session during a call; CallKit owns it.
@MainActor
final class CallSpeechSpeaker: CallSpeaking {
    private let speaker: AppleSpeechSpeaker
    private var onFinish: (() -> Void)?

    init(speaker: AppleSpeechSpeaker? = nil) {
        let speaker = speaker ?? AppleSpeechSpeaker()
        self.speaker = speaker
        speaker.managesAudioSession = false
        speaker.onFinish = { [weak self] in
            let finish = self?.onFinish
            self?.onFinish = nil
            finish?()
        }
    }

    var isSpeaking: Bool { speaker.isSpeaking }

    /// Follows the voice chosen in Settings, re-read when a call starts.
    func apply(preference: VoicePreference) {
        speaker.preference = preference
    }

    func speak(_ text: String, then: @escaping () -> Void) {
        onFinish = then
        speaker.speak(text)
    }

    func stop() {
        onFinish = nil
        speaker.stop()
    }
}

/// The talker's `/chat` endpoint behind `CallTranscribing`.
struct TalkerCallClient: CallTranscribing {
    let client: TalkerClient

    func ask(_ text: String) async throws -> String {
        try await client.chat(text).reply
    }
}
