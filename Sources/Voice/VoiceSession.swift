import Foundation
import Observation

/// Owns the push-to-talk cycle: permission, listen, transcribe, send, speak.
/// The chat screen holds one of these so leaving the screen stops everything.
/// The flow steps live in `VoiceSession+Flow.swift` to keep both files short.
@MainActor
@Observable
final class VoiceSession {
    /// Read by the composer; written only by the flow steps.
    var state: VoiceState = .idle
    var liveTranscript = ""
    /// A transcript that could not be sent, so the composer can put the words
    /// back in the text field instead of losing them.
    private(set) var unsentTranscript: String?

    /// The transcript and the natural reply from the talker. The chat screen
    /// shows both lines; the session speaks the reply.
    var onReply: (@MainActor (_ prompt: String, _ reply: String) -> Void)?
    /// Set by the chat screen so the session builds a client from the current
    /// server address each time it sends.
    var makeClient: @MainActor () -> TalkerClient? = { nil }

    let capture = SpeechCapture()
    let speaker: VoiceSpeaking
    var sendTask: Task<Void, Never>?
    var startTask: Task<Void, Never>?
    /// Bumped on cancel so a step that was waiting on the recognizer cannot
    /// resume and send after the screen is gone.
    var generation = 0
    /// True only while the user keeps a finger on the mic button.
    var holding = false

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
            self.fail("Recording stopped. Hold the mic to try again.")
        }
    }

    // MARK: - Press to talk

    /// The user touched the mic. A press while a reply plays stops the reply
    /// instead of recording, so one gesture never does two things.
    func pressBegan() {
        if case .speaking = state {
            stopSpeaking()
            return
        }
        guard !state.isBusy, !state.isRecording else { return }
        holding = true
        unsentTranscript = nil
        beginListening()
    }

    /// The finger came up. A very short press is treated as a hint, never as a
    /// turn, so a stray tap cannot send an empty message.
    func pressEnded(held seconds: TimeInterval) {
        holding = false
        switch state {
        case .listening:
            if seconds < 0.35 {
                abandon("Hold the mic while you talk, then let go to send.")
            } else {
                Task { await finishListening() }
            }
        case .requestingPermission:
            if seconds < 0.35 {
                abortStart()
                fail("Hold the mic while you talk, then let go to send.")
            }
        case .idle, .transcribing, .sending, .speaking, .error, .unavailable:
            break
        }
    }

    /// The finger slid off the button or the screen is going away mid-press.
    func pressCancelled() {
        holding = false
        switch state {
        case .listening:
            abandon(nil)
        case .requestingPermission:
            abortStart()
        default:
            break
        }
    }

    /// VoiceOver and the keyboard use a plain toggle: start, send, or stop.
    func toggle() async {
        switch state {
        case .listening:
            holding = false
            await finishListening()
        case .requestingPermission, .transcribing, .sending:
            return
        case .speaking:
            stopSpeaking()
        case .idle, .error, .unavailable:
            holding = true
            beginListening()
        }
    }

    func cancel() {
        holding = false
        abandon(nil)
        speaker.stop()
        // `abandon(nil)` keeps `.speaking` so a slide-off does not cut a reply
        // short. Leaving the screen must stop it, so clear it here.
        if case .speaking = state { state = .idle }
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

    /// Hands back a transcript that failed to send, once.
    func takeUnsentTranscript() -> String? {
        let text = unsentTranscript
        unsentTranscript = nil
        return text
    }

    // MARK: - Shared transitions

    func noteSpeechFinished() {
        if case .speaking = state { state = .idle }
    }

    func fail(_ message: String) {
        state = .error(message)
    }

    /// Keeps the transcript for the text field and says where it went.
    func keepForTyping(_ text: String, message: String) {
        unsentTranscript = text
        fail("\(message) Your words are in the text box.")
    }

    func message(for error: Error) -> String {
        if let talker = error as? TalkerError {
            return talker.localizedDescription
        }
        if let voice = error as? VoiceError {
            return voice.localizedDescription
        }
        return error.localizedDescription
    }
}
