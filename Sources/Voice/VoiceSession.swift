import Foundation
import Observation

/// Owns the push-to-talk cycle: permission, listen, transcribe, send, speak.
/// The chat screen holds one of these so leaving the screen stops everything.
@MainActor
@Observable
final class VoiceSession {
    private(set) var state: VoiceState = .idle
    private(set) var liveTranscript = ""

    /// The transcript and the natural reply from the talker. The chat screen
    /// shows both lines; the session speaks the reply.
    var onReply: (@MainActor (_ prompt: String, _ reply: String) -> Void)?
    /// Set by the chat screen so the session builds a client from the current
    /// server address each time it sends.
    var makeClient: @MainActor () -> TalkerClient? = { nil }

    private let capture = SpeechCapture()
    private let speaker: VoiceSpeaking
    private var sendTask: Task<Void, Never>?
    /// Bumped on cancel so a step that was waiting on the recognizer cannot
    /// resume and send after the screen is gone.
    private var generation = 0

    /// Default arguments are evaluated in a nonisolated context, so the
    /// Apple speaker is built in an initializer body instead.
    convenience init() {
        self.init(speaker: AppleSpeechSpeaker())
    }

    init(speaker: VoiceSpeaking) {
        self.speaker = speaker
        self.speaker.onFinish = { [weak self] in self?.noteSpeechFinished() }
        self.capture.onTranscript = { [weak self] text in
            self?.liveTranscript = text
        }
        self.capture.onInterrupted = { [weak self] in
            guard let self, case .listening = self.state else { return }
            self.fail("Recording stopped. Tap the mic to try again.")
        }
    }

    // MARK: - Push to talk

    /// Tap model: first tap listens, second tap sends. A tap while the reply
    /// plays stops the speaker instead.
    func toggle() async {
        switch state {
        case .listening:
            await finishListening()
        case .requestingPermission, .transcribing, .sending:
            return
        case .speaking:
            stopSpeaking()
        case .idle, .error:
            await beginListening()
        }
    }

    func cancel() {
        generation += 1
        sendTask?.cancel()
        sendTask = nil
        capture.cancel()
        speaker.stop()
        liveTranscript = ""
        state = .idle
    }

    func stopSpeaking() {
        speaker.stop()
        if case .speaking = state { state = .idle }
    }

    /// Speaks a reply. Used for voice turns and for typed replies the user
    /// asked to hear.
    func speak(_ text: String) {
        let body = text.trimmed
        guard !body.isEmpty else { return }
        state = .speaking
        speaker.speak(body)
    }

    // MARK: - Steps

    private func beginListening() async {
        generation += 1
        let run = generation
        state = .requestingPermission
        liveTranscript = ""

        guard await VoicePermission.microphoneGranted() else {
            fail("Microphone access is off. Turn it on in Settings to talk to Slaw.")
            return
        }
        guard await VoicePermission.speechGranted() else {
            fail("Speech recognition is off. Turn it on in Settings to talk to Slaw.")
            return
        }
        guard run == generation else { return }

        do {
            try capture.start()
            state = .listening
        } catch {
            fail(message(for: error))
        }
    }

    private func finishListening() async {
        let run = generation
        state = .transcribing
        let text = (await capture.stop()).trimmed
        guard run == generation else { return }
        liveTranscript = text
        guard !text.isEmpty else {
            fail("I didn't catch that. Tap the mic and try again.")
            return
        }
        await send(text)
    }

    private func send(_ text: String) async {
        let run = generation
        state = .sending
        guard let client = makeClient() else {
            fail(TalkerError.badURL.localizedDescription)
            return
        }
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await client.chat(text)
                guard !Task.isCancelled, run == self.generation else { return }
                let body = reply.reply.trimmed
                guard !body.isEmpty else {
                    self.fail("The talker sent an empty reply.")
                    return
                }
                self.onReply?(text, body)
                self.speak(body)
            } catch {
                guard !Task.isCancelled, run == self.generation else { return }
                self.fail(self.message(for: error))
            }
        }
    }

    private func noteSpeechFinished() {
        if case .speaking = state { state = .idle }
    }

    private func fail(_ message: String) {
        state = .error(message)
    }

    private func message(for error: Error) -> String {
        if let talker = error as? TalkerError {
            return talker.localizedDescription
        }
        if let voice = error as? VoiceError {
            return voice.localizedDescription
        }
        return error.localizedDescription
    }
}
