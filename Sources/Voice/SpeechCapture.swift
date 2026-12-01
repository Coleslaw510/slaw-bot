import AVFoundation
import Speech
import os

/// Microphone capture plus Apple's speech recognizer. Audio stays in memory and
/// goes to Apple's on-device recognizer when supported; nothing is uploaded to
/// the Slaw Bot VM. Call-mode mute and session observers live in
/// `SpeechCapture+Session.swift`; the result handling lives in
/// `SpeechCapture+Results.swift`.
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

    let recognizer = SFSpeechRecognizer(locale: Locale.current)
    let log = Logger(subsystem: "com.slawbot.app", category: "SpeechCapture")
    var engine: AVAudioEngine?
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    /// Identifies the live recognizer task, so a callback from a cancelled task
    /// is ignored instead of restarting or ending the turn.
    var taskToken = 0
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
    /// Format the tap was installed with, reused after a restart or an unmute.
    var tapFormat: AVAudioFormat?
    var muted = false
    var callModeCapture = false
    /// Call-mode restart rules. Pure, so the decision is testable on Linux.
    var restart = RecognitionRestart()
    /// A call-mode recognizer ended while muted. There is no tap to feed a new
    /// task, so the restart waits until unmute installs one.
    var restartPending = false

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

        // Each turn starts with the on-device preference and a clear loop
        // guard. A fallback from a previous turn must not make this one send
        // audio to Apple's service without first trying the local model.
        restart.beginTurn()
        let request = makeRequest()
        log.info("Start capture callMode=\(String(callMode), privacy: .public) onDevice=\(String(request.requiresOnDeviceRecognition), privacy: .public)")

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        tapInstalled = true
        tapFormat = format

        finalText = nil
        lastPartial = ""
        restartPending = false
        makeRecognitionTask(request)

        engine.prepare()
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            task?.cancel()
            task = nil
            taskToken += 1
            deactivateSession()
            throw VoiceError.engine(error.localizedDescription)
        }

        self.engine = engine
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
        restartPending = false
        stopEngine()
        request?.endAudio()
        request = nil
        if cancelTask {
            task?.cancel()
            task = nil
            // A cancelled task still delivers its error callback; bump the
            // token so it cannot act on the turn that follows.
            taskToken += 1
        }
        stopObservingInterruption()
        deactivateSession()
    }

    /// Clears the recognizer once its last result is in and releases audio.
    func finished() {
        task?.cancel()
        task = nil
        taskToken += 1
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
