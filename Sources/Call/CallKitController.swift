import Foundation
import CallKit
import AVFoundation
import os

/// CallKit owner for a user-started, VoIP-style call. It supplies the system
/// call UI and the audio-session lifetime; it carries no audio. The
/// conversation still runs over the existing talker and Apple speech pipeline.
///
/// CallKit activates the session before it reports `didActivate`, so the
/// coordinator configures the category from that callback and never before it.
/// Nothing here dials a phone number: the handle is a generic label,
/// "Slaw Bot".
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

    /// The provider and the controller live as long as this object, which the
    /// chat owns for the whole session. A provider released before the call
    /// ends stops receiving delegate callbacks, and a released controller
    /// cannot start the next call, so both are created once and never dropped
    /// while a call is up.
    private var provider: CXProvider?
    private let controller = CXCallController()
    private var interruptionObserver: NSObjectProtocol?
    let log = Logger(subsystem: "com.slawbot.app", category: "CallKit")

    var activeCallID: UUID?
    /// The UUID whose start transaction was requested. Set before the request
    /// so a second tap cannot ask CallKit for the same call twice; CallKit
    /// answers that with `callUUIDAlreadyExists`.
    var requestedStartID: UUID?
    /// True between the start request and `didActivate`. A timeout only means
    /// a failed call while this is set; a slow hang-up is harmless.
    var awaitingActivation = false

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

    /// Builds the provider and sets the delegate once. The configuration and
    /// the delegate are in place before any transaction is requested, because
    /// a provider that is unknown or undelegated is refused with
    /// `unknownCallProvider`.
    private func ensureProvider() -> CXProvider {
        if let provider { return provider }
        let provider = CXProvider(configuration: Self.providerConfiguration)
        provider.setDelegate(self, queue: .main)
        self.provider = provider
        log.info("CXProvider created and delegate set")
        return provider
    }

    // MARK: - Outgoing call

    /// Asks CallKit to start the call. The provider's start callback activates
    /// audio; the app reports "connected" only after its own setup finishes.
    ///
    /// Only one outgoing call exists at a time, so a second start while one is
    /// pending is ignored rather than sent as another transaction. A real
    /// retry calls `forgetFinishedCall()` first, which clears `requestedStartID`, so it is
    /// free to start a new UUID.
    func start(id: UUID) async throws {
        _ = ensureProvider()
        if let requestedStartID {
            log.notice("Start ignored: \(id.uuidString, privacy: .public) while \(requestedStartID.uuidString, privacy: .public) is pending")
            return
        }
        requestedStartID = id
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
            log.info("Start transaction accepted for \(id.uuidString, privacy: .public)")
        } catch {
            // CallKit refused the call, so it never existed. Clear everything
            // so the screen can retry with a fresh UUID and the next teardown
            // does not report an unknown call.
            log.error("Start transaction refused: \(CallKitErrorReport.describe(error), privacy: .public)")
            activeCallID = nil
            requestedStartID = nil
            awaitingActivation = false
            stopObservingInterruption()
            throw CallKitErrorReport.failure(for: error)
        }
    }

    func reportConnecting(id: UUID) {
        provider?.reportOutgoingCall(with: id, startedConnectingAt: Date())
    }

    /// Only called once the audio session and the first turn are ready.
    func reportConnected(id: UUID) {
        provider?.reportOutgoingCall(with: id, connectedAt: Date())
    }

    /// Ends from inside the app. The provider's end callback performs the
    /// actual teardown, so there is one path.
    func end(id: UUID) async {
        do {
            try await request(CXTransaction(action: CXEndCallAction(call: id)))
        } catch {
            // The end transaction was refused. Report the call ended directly
            // so the system call UI cannot linger; `abandon` alone would skip
            // it once the ids are already cleared.
            log.error("End transaction refused: \(CallKitErrorReport.describe(error), privacy: .public)")
            provider?.reportCall(with: id, endedAt: Date(), reason: .failed)
            activeCallID = nil
            requestedStartID = nil
            awaitingActivation = false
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
        requestedStartID = nil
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
            log.error("Mute transaction refused: \(CallKitErrorReport.describe(error), privacy: .public)")
        }
    }

    /// Forgets a finished call so the next start gets a new UUID and a new
    /// transaction. Called by the screen when it returns to idle.
    ///
    /// Not named `release()`: `NSObject` carries that selector as unavailable
    /// on Darwin, and an unavailable inherited method cannot witness a
    /// protocol requirement.
    func forgetFinishedCall() {
        activeCallID = nil
        requestedStartID = nil
        awaitingActivation = false
        stopObservingInterruption()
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

    /// Also called from the delegate file when a call ends or resets.
    func stopObservingInterruption() {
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
