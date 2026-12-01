import Foundation
import CallKit
import AVFoundation
import os

/// The CXProviderDelegate callbacks. Split from CallKitController.swift so
/// both files stay short. Every callback hops to the main actor, because
/// CallKit may call on its own queue.
extension CallKitController: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.log.notice("Provider reset")
            // CallKit dropped every call. Release the ids so the next start is
            // a fresh call, then let the coordinator return to idle.
            self.activeCallID = nil
            self.requestedStartID = nil
            self.awaitingActivation = false
            self.stopObservingInterruption()
            self.onEndedBySystem?()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            action.fulfill()
            // CallKit now activates the session; the category is set in
            // `didActivate` so the app never configures it first.
            self.log.info("Start action performed for \(action.callUUID.uuidString, privacy: .public)")
            self.reportConnecting(id: action.callUUID)
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            action.fulfill()
            self.log.info("End action performed")
            self.activeCallID = nil
            self.requestedStartID = nil
            self.awaitingActivation = false
            self.stopObservingInterruption()
            self.onEndedBySystem?()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        Task { @MainActor [weak self] in
            action.fulfill()
            self?.onMutedBySystem?(action.isMuted)
        }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.log.info("Audio session activated by CallKit")
            self.awaitingActivation = false
            self.onAudioActivated?()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.log.info("Audio session deactivated by CallKit")
            self.stopObservingInterruption()
            self.onAudioDeactivated?()
        }
    }

    nonisolated func provider(
        _ provider: CXProvider,
        timedOutPerforming action: CXAction
    ) {
        Task { @MainActor [weak self] in
            // A timed-out hang-up is already on its way out; only a start that
            // never activated leaves the app stuck on a dead call.
            guard let self, self.awaitingActivation else { return }
            self.log.error("Start action timed out before audio activated")
            self.awaitingActivation = false
            self.onStartFailed?("The system call did not start.")
        }
    }
}
