import Foundation

/// The end and teardown paths, including timer control. Split from
/// CallCoordinator.swift so both files stay short.
extension CallCoordinator {
    // MARK: - End

    /// End from the call screen or the system call UI. The call UI is told
    /// first so the system call goes away, then teardown runs here.
    func hangUp() {
        guard state.isActive, let id = state.callID else { return }
        pendingEndReason = .userHangUp
        system.requestEnd(id: id)
        finish(.userHangUp, notifySystem: false)
    }

    /// The user tapped End in the system call UI, or CallKit reset. Without a
    /// reason of our own the system is the one that ended the call.
    func systemEndedCall() {
        let reason = pendingEndReason ?? .systemEnded
        pendingEndReason = nil
        finish(reason, notifySystem: false)
    }

    /// Ends once, from a failure or a direct call. Late callbacks are ignored
    /// because the state machine keeps the first reason.
    func end(_ reason: CallEndReason) {
        finish(reason, notifySystem: true)
    }

    func finish(_ reason: CallEndReason, notifySystem: Bool) {
        guard state.end(reason) else { return }
        // The reason has been applied; a later call must not inherit it.
        pendingEndReason = nil
        generation += 1
        stopTicker()
        sendTask?.cancel()
        sendTask = nil
        let id = state.callID
        bargeWatching = false
        bargeDetector.stop()
        listener.endCall()
        speaker.stop()
        // Release the audio category and CallKit's ids even when the call never
        // activated, so a failed start leaves nothing behind for Try Again.
        audio.restoreAfterCall()
        // A hang-up already left through `CXEndCallAction`; every other end
        // (a refused transaction, a capture failure, an interruption) reports
        // through CallKit here.
        if notifySystem, let id {
            system.reportEnded(id: id)
        }
        system.forgetFinishedCall()
        // The call is done. Drop the id so the screen shows idle and the next
        // start cannot reuse it.
        state.clearCallID()
    }

    /// Clears a finished call so the screen returns to idle.
    func reset() {
        state.reset()
    }

    /// Ends the call, but keeps the user's words for the draft box first.
    func keepTranscript(_ text: String, reason: CallEndReason) {
        onUnsentTranscript?(text)
        end(reason)
    }

    func startTicker() {
        stopTicker()
        let interval = tickInterval
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    func stopTicker() {
        tickTask?.cancel()
        tickTask = nil
    }

    /// `VoiceError` and `TalkerError` are `LocalizedError`, so this reads as the
    /// sentence the user should see.
    func message(for error: Error) -> String {
        error.localizedDescription
    }
}
