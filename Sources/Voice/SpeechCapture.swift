import AVFoundation
import Speech

/// Microphone capture plus Apple's speech recognizer. Audio stays in memory and
/// goes to Apple's on-device recognizer when the device supports it; nothing is
/// uploaded to the Slaw Bot VM.
@MainActor
final class SpeechCapture {
    /// Live text while the user speaks. Called on the main actor.
    var onTranscript: (@MainActor (String) -> Void)?
    /// A phone call or Siri took the microphone. The session leaves the
    /// listening state; the transcript so far is kept.
    var onInterrupted: (@MainActor () -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var waiter: CheckedContinuation<String, Never>?
    private var timeout: Task<Void, Never>?
    private var finalText: String?
    private var lastPartial = ""
    private var recording = false
    private var interruptionObserver: NSObjectProtocol?

    var isRecording: Bool { recording }

    // MARK: - Lifecycle

    func start() throws {
        guard !recording else { return }
        tearDown(cancelTask: true)
        guard let recognizer, recognizer.isAvailable else {
            throw VoiceError.recognizerUnavailable
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true, options: [])
        } catch {
            throw VoiceError.audioSession(error.localizedDescription)
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            deactivateSession()
            throw VoiceError.noAudioInput
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Prefer Apple's on-device path. If the device cannot do it, Apple's
        // own service handles the audio; the VM never receives raw audio.
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        finalText = nil
        lastPartial = ""
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                self?.handle(text: text, isFinal: isFinal, failed: failed)
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            task?.cancel()
            task = nil
            deactivateSession()
            throw VoiceError.engine(error.localizedDescription)
        }

        self.engine = engine
        self.request = request
        recording = true
        observeInterruption()
    }

    /// Ends capture and waits briefly for the final transcript. The recognizer
    /// keeps its task and its audio session so it can deliver that last result;
    /// a timeout or a cancel tears both down instead.
    func stop() async -> String {
        guard recording else { return bestText }
        recording = false
        endCapture()
        if let finalText, !finalText.isEmpty {
            finished()
            return finalText
        }

        return await withCheckedContinuation { continuation in
            // A previous waiter can only exist after a timeout that has not
            // fired yet. Resolve it first so no continuation is ever lost.
            deliver()
            waiter = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.timeoutFired()
            }
        }
    }

    /// Drops the current capture without waiting for a transcript.
    func cancel() {
        recording = false
        tearDown(cancelTask: true)
        deliver()
        finalText = nil
        lastPartial = ""
    }

    // MARK: - Internals

    private var bestText: String {
        if let finalText, !finalText.isEmpty { return finalText }
        return lastPartial
    }

    /// Stops the microphone but leaves the recognizer and the audio session
    /// running for the final result.
    private func endCapture() {
        stopEngine()
        request?.endAudio()
        request = nil
        stopObservingInterruption()
    }

    private func stopEngine() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    private func tearDown(cancelTask: Bool) {
        stopEngine()
        request?.endAudio()
        request = nil
        if cancelTask {
            task?.cancel()
            task = nil
        }
        stopObservingInterruption()
        deactivateSession()
    }

    /// Clears the recognizer once its last result is in and releases audio.
    private func finished() {
        task?.cancel()
        task = nil
        deactivateSession()
    }

    private func deactivateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // The session may already be inactive.
        }
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            lastPartial = text
            onTranscript?(text)
        }
        guard isFinal || failed else { return }
        finalText = lastPartial
        let stoppedWhileHeld = recording
        if stoppedWhileHeld {
            // The recognizer gave up while the button was still held (for
            // example, no speech was detected). Stop the microphone too, or it
            // keeps the session active behind a state that is no longer live.
            recording = false
            stopEngine()
            request?.endAudio()
            request = nil
            stopObservingInterruption()
        }
        finished()
        deliver()
        if stoppedWhileHeld, failed {
            // Let the session leave `.listening`; it keeps the transcript so far.
            onInterrupted?()
        }
    }

    /// The final result never arrived. Use what was heard so far and release
    /// the recognizer and audio session.
    private func timeoutFired() {
        timeout = nil
        finished()
        deliver()
    }

    /// Resolves the pending `stop()` exactly once.
    private func deliver() {
        timeout?.cancel()
        timeout = nil
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: bestText)
    }

    private func observeInterruption() {
        stopObservingInterruption()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor [weak self] in
                guard let self, self.recording else { return }
                self.recording = false
                self.tearDown(cancelTask: true)
                self.deliver()
                self.onInterrupted?()
            }
        }
    }

    private func stopObservingInterruption() {
        guard let interruptionObserver else { return }
        NotificationCenter.default.removeObserver(interruptionObserver)
        self.interruptionObserver = nil
    }
}
