import AVFoundation

/// Recognizer results and the small teardown helpers they need. Split from
/// `SpeechCapture.swift` to keep both files short; the stored state lives there.
extension SpeechCapture {
    func handle(text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            lastPartial = text
            onTranscript?(text)
        }
        guard isFinal || failed else { return }
        if isFinal, let text, !text.isEmpty {
            onFinalTranscript?(text)
        }
        finalText = lastPartial
        let stoppedWhileHeld = recording && !callModeCapture
        if stoppedWhileHeld {
            // The recognizer gave up while the button was held; stop the mic.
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

    /// The final result never arrived; use what was heard and release audio.
    func timeoutFired() {
        timeout = nil
        finished()
        deliver()
    }
}
