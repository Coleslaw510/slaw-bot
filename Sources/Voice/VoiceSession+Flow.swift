import Foundation

/// The steps behind a voice turn: ask for permission, record, transcribe, send
/// to the talker, speak the reply. Split from `VoiceSession.swift` so both
/// files stay short.
extension VoiceSession {
    func beginListening() {
        generation += 1
        let run = generation
        state = .requestingPermission
        liveTranscript = ""
        startTask?.cancel()
        startTask = Task { [weak self] in
            guard let self else { return }
            guard await VoicePermission.microphoneGranted() else {
                self.stopStart(
                    run,
                    message: "Microphone access is off. Turn it on in Settings, or type your message.",
                    settings: true
                )
                return
            }
            guard run == self.generation, self.holding else {
                self.stopStart(run, message: nil, settings: false)
                return
            }
            guard await VoicePermission.speechGranted() else {
                self.stopStart(
                    run,
                    message: "Speech recognition is off. Turn it on in Settings, or type your message.",
                    settings: true
                )
                return
            }
            guard run == self.generation, self.holding else {
                self.stopStart(run, message: nil, settings: false)
                return
            }
            do {
                try self.capture.start()
                self.state = .listening
            } catch {
                self.stopStart(run, message: self.message(for: error), settings: false)
            }
        }
    }

    func finishListening() async {
        let run = generation
        state = .transcribing
        let text = (await capture.stop()).trimmed
        guard run == generation else { return }
        liveTranscript = text
        guard !text.isEmpty else {
            fail("I didn't catch that. Hold the mic and try again.")
            return
        }
        await send(text)
    }

    func send(_ text: String) async {
        let run = generation
        state = .sending
        guard let client = makeClient() else {
            keepForTyping(text, message: TalkerError.badURL.localizedDescription)
            return
        }
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await client.chat(text)
                guard !Task.isCancelled, run == self.generation else { return }
                self.sendTask = nil
                let body = reply.reply.trimmed
                guard !body.isEmpty else {
                    self.keepForTyping(text, message: "The talker sent an empty reply.")
                    return
                }
                self.onReply?(text, body)
                self.speak(body)
            } catch {
                guard !Task.isCancelled, run == self.generation else { return }
                self.sendTask = nil
                self.keepForTyping(text, message: self.message(for: error))
            }
        }
    }

    /// Stops a start that is still waiting on permission. Bumping the
    /// generation makes the pending continuation harmless.
    func abortStart() {
        generation += 1
        startTask?.cancel()
        startTask = nil
        capture.cancel()
        liveTranscript = ""
        if state.isBusy { state = .idle }
    }

    /// Drops the current turn. A hint is shown when the user did something the
    /// app should explain, such as a tap instead of a hold.
    func abandon(_ hint: String?) {
        generation += 1
        startTask?.cancel()
        startTask = nil
        sendTask?.cancel()
        sendTask = nil
        capture.cancel()
        liveTranscript = ""
        if let hint {
            fail(hint)
        } else if state != .speaking {
            state = .idle
        }
    }

    /// Applies a permission or start result only for the current run.
    func stopStart(_ run: Int, message: String?, settings: Bool) {
        guard run == generation else { return }
        startTask = nil
        guard let message else {
            state = .idle
            return
        }
        if settings {
            state = .unavailable(message)
        } else {
            fail(message)
        }
    }
}
