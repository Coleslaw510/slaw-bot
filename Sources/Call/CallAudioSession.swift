import Foundation
import AVFoundation

/// Applies `CallAudioPlan` to the real `AVAudioSession`.
///
/// CallKit owns activation. This class only sets the category and mode, remembers
/// the previous ones, and restores them after the call.
@MainActor
final class CallAudioSession: CallAudioSessioning {
    private let session = AVAudioSession.sharedInstance()
    private var previous = CallAudioPlan.defaultRestore
    /// False until `activateForCall` has run, so a failed start does not put
    /// the whole app back to `soloAmbient`.
    private var configured = false

    var hasExternalRoute: Bool {
        session.currentRoute.outputs.contains { output in
            switch output.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                return true
            default:
                return false
            }
        }
    }

    /// Voice-chat category. Do not call `setActive`: CallKit does that in its
    /// own activation callback, and activating first fights it.
    func activateForCall() throws {
        previous = CallAudioPlan.Restore(
            category: session.category.rawValue,
            mode: session.mode.rawValue
        )
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [.allowBluetooth, .defaultToSpeaker]
            )
        } catch {
            throw VoiceError.audioSession(error.localizedDescription)
        }
        configured = true
    }

    /// Back to what the app used before the call, so push-to-talk and typed
    /// chat behave unchanged.
    func restoreAfterCall() {
        guard configured else { return }
        configured = false
        // `Category` and `Mode` are string-backed and their initializers are
        // not failable, so an unknown value simply does nothing useful. The
        // stored pair always came from the live session.
        let category = AVAudioSession.Category(rawValue: previous.category)
        let mode = AVAudioSession.Mode(rawValue: previous.mode)
        // No options: the record category rejects mixing, and the next capture
        // or playback call sets its own options anyway.
        try? session.setCategory(category, mode: mode, options: [])
    }

    /// Ask for the built-in speaker only when no headset is attached. With a
    /// headset the system keeps the headset route.
    func preferSpeaker(_ speaker: Bool) {
        guard !hasExternalRoute else { return }
        // `.speaker` routes to the loudspeaker; `.none` hands the choice back
        // to the system, which picks the receiver for a voice call.
        try? session.overrideOutputAudioPort(speaker ? .speaker : .none)
    }
}
