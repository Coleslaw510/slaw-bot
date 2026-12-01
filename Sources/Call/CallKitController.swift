import Foundation
import CallKit
import AVFoundation

/// CallKit owner for a user-started, VoIP-style call. It supplies the system
/// call UI and the audio-session lifetime; it carries no audio. The
/// conversation still runs over the existing talker and Apple speech pipeline.
///
/// CallKit activates the session before it reports `didActivate`, so the
/// coordinator starts capture from that callback. Nothing here dials a phone
/// number: the handle is a generic label, "Slaw Bot".
@MainActor
final class CallKitController: NSObject {
    var onAudioActivated: (() -> Void)?
    var onAudioDeactivated: (() -> Void)?
    var onEndedBySystem: (() -> Void)?
    /// A phone call, Siri or another app took the audio while the call was up.
    /// CallKit may not deactivate the session in every case, so the app ends
    /// the call itself instead of waiting.
    var onInterrupted: (() -> Void)?
    var onMutedBySystem: ((Bool) -> Void)?
    var onStartFailed: ((String) -> Void)?

    private var provider: CXProvider?
    private let controller = CXCallController()
    private var interruptionObserver: NSObjectProtocol?
    private(set) var activeCallID: UUID?
    /// True between the start request and `didActivate`. A timeout only means
    /// a failed call while this is set; a slow hang-up is harmless.
    private var awaitingActivation = false

    static let handleValue = "Slaw Bot"

    static var providerConfiguration: CXProviderConfiguration {
        // The named initializer is the current API; the no-argument form is
        // deprecated. The name is what the system call UI shows.
        let configuration = CXProviderConfiguration(localizedName: "Slaw Bot")
        configuration.supportsVideo = false
        configuration.supportedHandleTypes = [.generic]
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.includesCallsInRecents = false
        return configuration
    }

    private func ensureProvider() -> CXProvider {
        if let provider { return provider }
        let provider = CXProvider(configuration: Self.providerConfiguration)
        provider.setDelegate(self, queue: .main)
        self.provider = provider
        return provider
    }

    // MARK: - Outgoing call

    /// Asks CallKit to start the call. The provider's start callback activates
    /// audio; the app reports "connected" only after its own setup finishes.
    func start(id: UUID) async throws {
        _ = ensureProvider()
        activeCallID = id
        let action = CXStartCallAction(
            call: id,
            handle: CXHandle(type: .generic, value: Self.handleValue)
        )
        action.isVideo = false
        awaitingActivation = true
        observeInterruption()
        do {
            try await request(CXTransaction(action: action))
        } catch {
            // CallKit refused the call, so it never existed. Clear the id so a
            // later teardown does not report an unknown call.
            activeCallID = nil
            awaitingActivation = false
            stopObservingInterruption()
            throw error
        }
    }

    func reportConnecting(id: UUID) {
        provider?.reportOutgoingCall(with: id, startedConnectingAt: Date())
    }

    func reportConnected(id: UUID) {
        provider?.reportOutgoingCall(with: id, connectedAt: Date())
    }

    /// Ends from inside the app. The provider's end callback performs the
    /// actual teardown, so there is one path.
    func end(id: UUID) async {
        do {
            try await request(CXTransaction(action: CXEndCallAction(call: id)))
        } catch {
            // CallKit already dropped it; tear down without the UI.
            abandon(id: id)
        }
        if activeCallID == nil { stopObservingInterruption() }
    }

    /// Ends a call the app cannot keep. Used for a failed setup or a lost
    /// backend, where reporting through the call UI would only stall.
    func abandon(id: UUID) {
        // Only a call CallKit knows about may be reported. A permission denial
        // ends before the request, and reporting an unknown UUID there is noise.
        guard activeCallID == id else { return }
        provider?.reportCall(with: id, endedAt: Date(), reason: .failed)
        activeCallID = nil
        awaitingActivation = false
        stopObservingInterruption()
    }

    /// Tells the system call UI that the app changed mute itself. CallKit has
    /// no "set mute" report, so it goes through the same action the system UI
    /// would send; the provider callback then confirms it.
    func reportMuted(id: UUID, muted: Bool) async {
        do {
            try await request(CXTransaction(action: CXSetMutedCallAction(call: id, muted: muted)))
        } catch {
            // The system UI keeps its old mute glyph; the app is still right.
        }
    }

    /// A cellular call or another audio owner can take the session without a
    /// deactivation callback on every iOS version. Watching the notification
    /// directly is the belt to CallKit's braces.
    private func observeInterruption() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began
            else { return }
            Task { @MainActor [weak self] in self?.onInterrupted?() }
        }
    }

    private func stopObservingInterruption() {
        guard let interruptionObserver else { return }
        NotificationCenter.default.removeObserver(interruptionObserver)
        self.interruptionObserver = nil
    }

    private func request(_ transaction: CXTransaction) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controller.request(transaction) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

// MARK: - CXProviderDelegate

extension CallKitController: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.activeCallID = nil
            self.awaitingActivation = false
            self.stopObservingInterruption()
            self.onEndedBySystem?()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            action.fulfill()
            // CallKit now activates the session; capture starts in
            // `didActivate` so the app never configures it first.
            self.reportConnecting(id: action.callUUID)
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            action.fulfill()
            self.activeCallID = nil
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
            self?.awaitingActivation = false
            self?.onAudioActivated?()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        Task { @MainActor [weak self] in
            self?.stopObservingInterruption()
            self?.onAudioDeactivated?()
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
            self.awaitingActivation = false
            self.onStartFailed?("The system call did not start.")
        }
    }
}
