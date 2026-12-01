import Foundation

/// The audio-session choices a two-way call needs, kept as plain values so the
/// rules can be tested on Linux. `CallAudioSession` applies them to
/// `AVAudioSession`; nothing here imports AVFoundation.
enum CallAudioPlan {
    /// Category for spoken conversation. `playAndRecord` is the only category
    /// that records while Slaw speaks, and `voiceChat` mode enables the
    /// echo-cancelling DSP that stops the reply from being heard as input.
    static let categoryName = "playAndRecord"
    static let modeName = "voiceChat"
    /// Hands-free profile for Bluetooth so the headset carries both directions.
    /// A2DP is output-only, so it is left out of a two-way call. Mix is off so
    /// the call owns the route.
    static let options: [String] = ["allowBluetooth", "defaultToSpeaker"]

    /// Speaker unless a headset is attached. Slaw is the only voice, so a
    /// hands-free conversation wants the loudspeaker; with a headset the
    /// system route is kept, and the user can still switch with CallKit.
    static func prefersSpeaker(hasExternalRoute: Bool) -> Bool {
        !hasExternalRoute
    }

    /// The previous category and mode, restored when the call ends so typed
    /// chat and push-to-talk behave exactly as before.
    struct Restore: Equatable {
        var category: String
        var mode: String
    }

    static let defaultRestore = Restore(category: "soloAmbient", mode: "default")

    /// A user-started call needs the microphone. When the permission is off the
    /// call must not start at all, rather than connecting to silence.
    static func canStart(microphoneGranted: Bool, speechGranted: Bool) -> CallEndReason? {
        if !microphoneGranted { return .microphoneDenied }
        if !speechGranted { return .speechDenied }
        return nil
    }

    /// An interruption that begins has taken the audio. The call ends, because
    /// a session that was interrupted cannot be trusted to resume cleanly.
    static func shouldEnd(forInterruptionBeginning isBeginning: Bool) -> Bool {
        isBeginning
    }
}
