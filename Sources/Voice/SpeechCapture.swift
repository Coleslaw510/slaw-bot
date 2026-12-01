import AVFoundation
import Speech

/// Microphone capture plus Apple's speech recognizer. Audio stays in memory and
/// goes to Apple's on-device recognizer when supported; nothing is uploaded to
/// the Slaw Bot VM. Call-mode mute and session observers live in
/// `SpeechCapture+Session.swift`.
@MainActor
final class SpeechCapture {
    var onTranscript: (@MainActor (String) -> Void)?
    /// The recognizer's final text for this turn. Call mode treats it as one
    /// end-of-utterance signal; push-to-talk keeps using `stop()`.
    var onFinalTranscript: (@MainActor (String) -> Void)?
    /// A phone call, Siri or a lost route took the microphone.
    var onInterrupted: (@MainActor () -> Void)?
    /// Headphones or Bluetooth changed the route. Call mode restarts capture on
    /// the new route instead of dropping the call.
    var onRouteChanged: (@MainActor () -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    var engine: AVAudioEngine?
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var interruptionObserver: NSObjectProtocol?
    var routeObserver: NSObjectProtocol?
    var waiter: CheckedContinuation<String, Never>?
    var timeout: Task<Void, Never>?
    var finalText: String?
    var lastPartial = ""
    var recording = false
    /// CallKit owns the session in call mode.
    var ownsSession = true
    var tapInstalled = false
    /// Format the tap was installed with, reused after an unmute.
    var tapFormat: AVAudioFormat?
    var muted = false
    var callModeCapture = false

    var isRecording: Bool { recording }
    var isMuted: Bool { muted }

    // MARK: - Lifecycle

    /// `callMode` leaves the category to CallKit.
    func start(callMode: Bool = false) throws {
        guard !recording else { return }
        // Ownership is set before the teardown, so call mode never
        // deactivates the session CallKit just activated.
        ownsSession = !callMode
        callModeCapture = callMode
        tearDown(cancelTask: true)
        guard let recognizer, recognizer.isAvailable else {
            throw VoiceError.recognizerUnavailable
        }

        if !callMode {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: [])
                try session.setActive(true, options: [])
            } catch {
                throw VoiceError.audioSession(error.localizedDescription)
            }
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
        tapInstalled = true
        self.tapFormat = format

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
            if !engine.isRunning { try engine.start() }
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            task?.cancel()
            task = nil
            deactivateSession()
            throw VoiceError.engine(error.localizedDescription)
        }

        self.engine = engine
        self.request = request
        recording = true
        observeInterruption()
        observeRouteChange()
    }

    /// Ends capture and waits for the final transcript.
    func stop() async -> String {
        guard recording else { return bestText }
        recording = false
        endCapture()
        if let finalText, !finalText.isEmpty {
            finished()
            return finalText
        }

        return await withCheckedContinuation { continuation in
            // Resolve any stale waiter first so no continuation is lost.
            deliver()
            waiter = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.timeoutFired()
            }
        }
    }

    /// Stops the mic for this turn but keeps the recognizer for the last
    /// result. Used between call turns.
    func endTurn() {
        guard recording else { return }
        recording = false
        endCapture()
    }

    /// Drops the capture without waiting.
    func cancel() {
        recording = false
        tearDown(cancelTask: true)
        deliver()
        finalText = nil
        lastPartial = ""
    }

    // MARK: - Internals

    /// What the recognizer produced so far.
    var bestText: String {
        if let finalText, !finalText.isEmpty { return finalText }
        return lastPartial
    }

    /// Stops the mic and moves on to the final result.
    func endCapture() {
        stopEngine()
        request?.endAudio()
        request = nil
        stopObservingInterruption()
    }

    func stopEngine() {
        guard let engine else { return }
        removeTap()
        engine.stop()
        self.engine = nil
        tapFormat = nil
    }

    /// Removes the tap once; `removeTap` without a tap is not a safe no-op.
    func removeTap() {
        guard tapInstalled, let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        tapInstalled = false
    }

    func tearDown(cancelTask: Bool) {
        muted = false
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
    func finished() {
        task?.cancel()
        task = nil
        deactivateSession()
    }

    func deactivateSession() {
        guard ownsSession else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // The session may already be inactive.
        }
    }

    /// Resolves the pending `stop()` exactly once.
    func deliver() {
        timeout?.cancel()
        timeout = nil
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: bestText)
    }
}
