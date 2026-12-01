import AVFoundation

/// Session events and the call-mode mute. Split from `SpeechCapture.swift` so
/// both files stay short; the stored state lives in that file.
extension SpeechCapture {
    /// Call mode mute. The tap is removed so nothing is appended; unmute
    /// installs a fresh tap on the same engine and the current request.
    func setMuted(_ value: Bool) {
        guard recording, muted != value else { return }
        muted = value
        if value {
            removeTap()
        } else if let engine, let format = tapFormat {
            if restartPending {
                // The recognizer ended while muted. Audio flows again, so start
                // the fresh task that could not be fed before.
                restartPending = false
                let next = makeRequest()
                engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    next.append(buffer)
                }
                tapInstalled = true
                makeRecognitionTask(next)
            } else if let request {
                engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    request.append(buffer)
                }
                tapInstalled = true
            }
        }
    }

    /// A phone call or Siri took the microphone. Recording stops and the
    /// session is told so call mode can pause instead of hanging.
    func beginInterruption() {
        guard recording else { return }
        recording = false
        tearDown(cancelTask: true)
        deliver()
        onInterrupted?()
    }

    func observeInterruption() {
        stopObservingInterruption()
        setObserver(forName: AVAudioSession.interruptionNotification) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor [weak self] in self?.beginInterruption() }
        }
    }

    /// Unplugged headphones or a Bluetooth change can move the route under the
    /// tap. Call mode restarts capture; push-to-talk treats it as an end.
    func observeRouteChange() {
        stopObservingRouteChange()
        setObserver(forName: AVAudioSession.routeChangeNotification) { [weak self] note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] != nil else { return }
            Task { @MainActor [weak self] in
                guard let self, self.recording else { return }
                if self.callModeCapture {
                    self.onRouteChanged?()
                } else {
                    self.onInterrupted?()
                }
            }
        }
    }

    func stopObservingInterruption() {
        guard let interruptionObserver else { return }
        NotificationCenter.default.removeObserver(interruptionObserver)
        self.interruptionObserver = nil
        stopObservingRouteChange()
    }

    func stopObservingRouteChange() {
        guard let routeObserver else { return }
        NotificationCenter.default.removeObserver(routeObserver)
        self.routeObserver = nil
    }

    private func setObserver(
        forName name: Notification.Name,
        handler: @escaping @Sendable (Notification) -> Void
    ) {
        let token = NotificationCenter.default.addObserver(
            forName: name,
            object: nil,
            queue: .main,
            using: handler
        )
        if name == AVAudioSession.interruptionNotification {
            interruptionObserver = token
        } else {
            routeObserver = token
        }
    }
}
