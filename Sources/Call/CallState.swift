import Foundation

/// What the call screen shows. A call is either not running, connecting,
/// talking, or finished with a reason.
enum CallPhase: String, Equatable, Sendable {
    case inactive
    case connecting
    /// Connected and listening for the user.
    case listening
    /// Connected but the microphone is off.
    case muted
    /// Waiting on the talker.
    case thinking
    /// Slaw's reply is playing.
    case speaking
    /// The call is down; the reason is shown.
    case ended

    var isConnected: Bool {
        switch self {
        case .connecting, .listening, .muted, .thinking, .speaking: return true
        case .inactive, .ended: return false
        }
    }

    /// The microphone is capturing speech in these phases.
    var isCapturing: Bool {
        self == .listening || self == .speaking
    }

    var label: String {
        switch self {
        case .inactive: return ""
        case .connecting: return "Connecting…"
        case .listening: return "Listening"
        case .muted: return "Muted"
        case .thinking: return "Thinking…"
        case .speaking: return "Speaking"
        case .ended: return "Call ended"
        }
    }
}

/// Why a call stopped. Every teardown path maps to one of these so the UI can
/// explain itself instead of showing a dead call with no reason.
enum CallEndReason: Equatable, Sendable {
    case userHangUp
    case microphoneDenied
    case speechDenied
    case audioFailure(String)
    case speechFailure(String)
    case backendFailure(String)
    case interrupted
    case appClosed
    case systemEnded

    var message: String {
        switch self {
        case .userHangUp: return "Call ended."
        case .microphoneDenied:
            return "Microphone access is off. Allow it in Settings to start a call."
        case .speechDenied:
            return "Speech recognition is off. Allow it in Settings to start a call."
        case .audioFailure(let detail): return "Audio could not start. \(detail)"
        case .speechFailure(let detail): return "Listening stopped. \(detail)"
        case .backendFailure(let detail): return "Slaw could not be reached. \(detail)"
        case .interrupted: return "The call was interrupted. Start a new call to continue."
        case .appClosed: return "The call ended because the chat was closed."
        case .systemEnded: return "The call was ended by the system."
        }
    }

    /// A permission problem cannot be fixed inside the app.
    var needsSettings: Bool {
        self == .microphoneDenied || self == .speechDenied
    }

    var offersRetry: Bool {
        switch self {
        case .userHangUp, .appClosed, .systemEnded: return false
        case .microphoneDenied, .speechDenied, .audioFailure, .speechFailure,
             .backendFailure, .interrupted: return true
        }
    }
}
