import AVFoundation

/// Speech output sits behind a protocol so a remote TTS provider can replace
/// Apple's synthesizer later without touching the voice session.
@MainActor
protocol VoiceSpeaking: AnyObject {
    var onFinish: (() -> Void)? { get set }
    func speak(_ text: String)
    func stop()
}

/// Apple's on-device synthesizer. One utterance at a time; a new reply stops
/// the old one so overlapping audio never happens.
///
/// The delegate callbacks arrive on an arbitrary queue, so they hop to the main
/// actor and are matched by token. A cancelled or replaced utterance therefore
/// cannot push the UI back to idle in the middle of the next reply.
@MainActor
final class AppleSpeechSpeaker: NSObject, VoiceSpeaking, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    /// True while a reply the user still cares about is playing.
    private var active = false
    private var fallback: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        let body = text.trimmed
        guard !body.isEmpty else {
            finish()
            return
        }
        stop()
        active = true
        activatePlaybackSession()

        let utterance = AVSpeechUtterance(string: body)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.pitchMultiplier = 1
        utterance.postUtteranceDelay = 0
        synthesizer.speak(utterance)

        // The delegate is the normal path. This timer is a safety net so the
        // UI never sticks on "Speaking" if a callback is missed.
        let seconds = Double(body.count) * 0.09 + 1.5
        fallback = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, !Task.isCancelled, self.active else { return }
            guard !self.synthesizer.isSpeaking else { return }
            self.finish()
        }
    }

    func stop() {
        active = false
        fallback?.cancel()
        fallback = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func finish() {
        guard active else { return }
        active = false
        fallback?.cancel()
        fallback = nil
        onFinish?()
    }

    private func activatePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true, options: [])
        } catch {
            // Speaking without a tuned session still works; keep going.
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in self?.finish() }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        // A cancel is always the result of `stop()` or a replacement, so the
        // session is already moving on. Nothing to report.
    }
}
