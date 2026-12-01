import AVFoundation
import Speech

/// Recognizer results and the small teardown helpers they need. Split from
/// `SpeechCapture.swift` to keep both files short; the stored state lives there.
extension SpeechCapture {
    /// One request for one task. Each task needs its own request, so a call-mode
    /// restart builds a new one rather than reusing the ended one, which Apple
    /// leaves unusable.
    func makeRequest() -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Prefer Apple's on-device path. A call-mode turn drops this only after
        // on-device recognition has already failed with no text, so the device
        // still keeps audio local whenever that path works.
        if restart.preferOnDevice, recognizer?.supportsOnDeviceRecognition == true {
            request.requiresOnDeviceRecognition = true
        }
        return request
    }

    /// Starts a recognition task and points the microphone tap at its request.
    func makeRecognitionTask(_ request: SFSpeechAudioBufferRecognitionRequest) {
        guard let recognizer else { return }
        self.request = request
        // Every task gets a token. A cancelled task still delivers its error
        // callback, and that callback must not act on the task that replaced
        // it, or a restart would loop on its own cancellation.
        taskToken += 1
        let token = taskToken
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, token == self.taskToken else { return }
                self.handle(text: text, isFinal: isFinal, failed: failed)
            }
        }
    }

    func handle(text: String?, isFinal: Bool, failed: Bool) {
        let heard = !(text ?? "").isEmpty
        if heard, let text {
            lastPartial = text
            restart.heardWords()
            onTranscript?(text)
        }
        guard isFinal || failed else { return }
        if isFinal, let text, heard {
            onFinalTranscript?(text)
        }
        // Call mode keeps the microphone open between utterances, but Apple's
        // recognition task ends by itself after one utterance (a silence
        // endpoint or a "no speech detected" error). The turn is still open, so
        // a fresh task must take over. Without this the call sits on
        // "Listening" with a dead recognizer and never hears the next phrase.
        if callModeCapture, recording {
            restartCallTurn(heard: heard, failed: failed)
            return
        }
        // Push-to-talk: the recognizer ended, so the held turn ends here.
        finalText = lastPartial
        let stoppedWhileHeld = recording
        if stoppedWhileHeld {
            recording = false
            stopEngine()
            request?.endAudio()
            request = nil
            stopObservingInterruption()
        }
        finished()
        deliver()
        if stoppedWhileHeld, failed {
            // Let the session leave `.listening`; it keeps the transcript.
            onInterrupted?()
        }
    }

    /// Starts the next task for the open call turn. Ordinary silence restarts
    /// forever; only a hot failure loop ends the turn, so the call cannot sit
    /// on "Listening" with a recognizer that never works.
    private func restartCallTurn(heard: Bool, failed: Bool) {
        switch restart.next(heard: heard, failed: failed, at: Date()) {
        case .fail:
            log.error("Recognizer is ending in a hot loop; ending the turn")
            finalText = lastPartial
            finished()
            deliver()
            onInterrupted?()
        case .restart(let dropOnDevice):
            if dropOnDevice {
                log.notice("On-device recognition gave no text; retrying with the service recognizer")
            }
            // A muted turn has no tap, so a new task would hear nothing. Wait
            // for unmute, which installs the tap and starts the task.
            if muted {
                restartPending = true
                task?.cancel()
                task = nil
                taskToken += 1
                return
            }
            restartRecognition()
        }
    }

    /// Swaps the ended recognizer for a fresh one on the same open turn. The
    /// engine keeps running, so only the tap and the task change.
    func restartRecognition() {
        task?.cancel()
        task = nil
        request?.endAudio()
        let next = makeRequest()
        if let engine, let format = tapFormat, !muted {
            removeTap()
            engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                next.append(buffer)
            }
            tapInstalled = true
        }
        log.info("Recognizer ended; restarting turn")
        makeRecognitionTask(next)
    }

    /// The final result never arrived; use what was heard and release audio.
    func timeoutFired() {
        timeout = nil
        finished()
        deliver()
    }
}
