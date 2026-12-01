import Foundation

/// The listening turn and the send/speak cycle. Split from
/// `CallCoordinator.swift` so both files stay short.
extension CallCoordinator {
    /// Starts one listening turn with a fresh gate.
    func beginListening() {
        guard state.isActive, !state.muted else { return }
        gate.applyRules(gateRules)
        gate.begin(at: now())
        state.beginListening()
        do {
            try listener.startTurn()
        } catch {
            end(.speechFailure(error.localizedDescription))
            return
        }
        startTicker()
    }

    /// One recognizer update. Apple's final result, a stable partial or a
    /// silence tick can each end the utterance; the gate picks one, so the
    /// same words are never sent twice.
    func heard(_ text: String, isFinal: Bool) {
        guard state.isActive else { return }
        // While Slaw speaks the microphone is only open for an interruption.
        // Anything that is just the reply leaking back is dropped by the
        // detector, so the app never answers itself.
        if state.phase == .speaking {
            bargeDetector.update(text, isFinal: isFinal, at: now())
            checkBargeIn()
            return
        }
        guard state.phase == .listening else { return }
        let before = gate.transcript
        handle(gate.update(text, isFinal: isFinal, at: now()))
        // Partial words are not a state change, but the screen shows them.
        if gate.transcript != before { onChange?() }
    }

    /// Timer tick while listening or while watching for a barge-in. Tests call
    /// it directly instead of sleeping.
    func tick() {
        guard state.isActive else { return }
        switch state.phase {
        case .listening:
            handle(gate.tick(at: now()))
        case .speaking:
            checkBargeIn()
        default:
            break
        }
    }

    func handle(_ actions: [UtteranceGate.Action]) {
        for action in actions {
            if case .submit(let text) = action { send(text) }
        }
    }

    /// Headphones were unplugged or Bluetooth moved. The call stays up and
    /// capture restarts on the new route, keeping any words already heard.
    func routeChanged() {
        guard state.isActive else { return }
        // A headset left or joined. Re-pick the output so an unplugged pair
        // does not leave the reply playing into a socket.
        audio.preferSpeaker(
            CallAudioPlan.prefersSpeaker(hasExternalRoute: audio.hasExternalRoute)
        )
        switch state.phase {
        case .listening:
            let partial = gate.transcript
            if UtteranceGate.isRealSentence(partial) {
                gate.begin(at: now())
                send(UtteranceGate.clean(partial))
            } else {
                stopTicker()
                listener.stopTurn()
                beginListening()
            }
        case .speaking:
            // Audio moved under the reply; stop it and listen on the new route.
            bargeIn()
        default:
            break
        }
    }

    /// A phone call interrupted capture. Stop, keep what was heard, and let
    /// the user restart instead of looping.
    func listeningInterrupted() {
        guard state.isActive, state.phase == .listening else { return }
        let partial = gate.transcript
        stopTicker()
        if UtteranceGate.isRealSentence(partial) {
            onUnsentTranscript?(UtteranceGate.clean(partial))
        }
        end(.interrupted)
    }

    /// Sends exactly one transcript. The state machine rejects a duplicate, so
    /// no path can submit the same utterance twice.
    func send(_ text: String) {
        guard let outgoing = state.accept(text, at: now()) else {
            // The machine refused a repeat or an empty line. Open a fresh turn
            // so the gate cannot stay latched on an utterance that was dropped.
            if state.phase == .listening { gate.begin(at: now()) }
            return
        }
        stopTicker()
        listener.stopTurn()

        guard let client = talker() else {
            keepTranscript(outgoing, reason: .backendFailure("The talker is not configured."))
            return
        }
        let run = generation
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await client.ask(outgoing)
                guard !Task.isCancelled, run == self.generation else { return }
                self.sendTask = nil
                let body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty else {
                    self.keepTranscript(
                        outgoing,
                        reason: .backendFailure("The talker sent an empty reply.")
                    )
                    return
                }
                self.onTurn?(outgoing, body)
                self.speak(body)
            } catch {
                guard !Task.isCancelled, run == self.generation else { return }
                self.sendTask = nil
                self.keepTranscript(outgoing, reason: .backendFailure(self.message(for: error)))
            }
        }
    }

    /// Speaks the reply. Capture stays live only to hear an interruption; the
    /// gate and the barge-in detector discard Slaw's own voice.
    func speak(_ text: String) {
        state.beginSpeaking()
        gate.rememberSpoken(text, at: now())
        // Muted during the reply: play it with the microphone still off. No
        // barge-in watch, because there is no capture to watch with.
        guard !state.muted else {
            bargeWatching = false
            speaker.speak(text) { [weak self] in self?.speechFinished() }
            return
        }
        bargeDetector.begin(reply: text, at: now())
        bargeWatching = true
        do {
            try listener.startTurn()
        } catch {
            bargeWatching = false
            speaker.stop()
            end(.speechFailure(error.localizedDescription))
            return
        }
        startTicker()
        speaker.speak(text) { [weak self] in self?.speechFinished() }
    }

    /// The reply finished; go back to listening.
    func speechFinished() {
        guard state.isActive, state.phase == .speaking else { return }
        bargeWatching = false
        bargeDetector.stop()
        stopTicker()
        listener.stopTurn()
        state.finishSpeaking()
        guard !state.muted else { return }
        beginListening()
    }

    /// The user speaks while Slaw talks: stop the audio and listen. The sound
    /// that triggered this is never submitted as a transcript.
    @discardableResult
    func bargeIn() -> Bool {
        guard state.isActive, state.phase == .speaking else { return false }
        speaker.stop()
        bargeWatching = false
        bargeDetector.stop()
        stopTicker()
        listener.stopTurn()
        state.finishSpeaking()
        gate.begin(at: now())
        beginListening()
        return true
    }

    /// Called for every recognizer update and tick while a reply plays.
    func checkBargeIn() {
        guard bargeWatching, bargeDetector.interruption(at: now()) != nil else { return }
        bargeIn()
    }
}
