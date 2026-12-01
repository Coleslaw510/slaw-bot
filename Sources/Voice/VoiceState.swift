import Foundation
import AVFoundation
import Speech

/// Push-to-talk states. One state is live at a time so the composer can show
/// exactly one thing: idle, waiting on the user, or waiting on the network.
enum VoiceState: Equatable {
    case idle
    case requestingPermission
    case listening
    case transcribing
    case sending
    case speaking
    case error(String)
    /// Voice cannot run until the user changes a system permission or the
    /// recognizer comes back. Typed chat keeps working in this state.
    case unavailable(String)

    var isRecording: Bool {
        if case .listening = self { return true }
        return false
    }

    /// A new recording must not start while one of these steps is in flight.
    var isBusy: Bool {
        switch self {
        case .requestingPermission, .transcribing, .sending: return true
        case .idle, .listening, .speaking, .error, .unavailable: return false
        }
    }

    /// The live transcript belongs on screen only while it is still being
    /// produced. Later states must show their own status line.
    var showsTranscript: Bool {
        switch self {
        case .listening, .transcribing: return true
        case .idle, .requestingPermission, .sending, .speaking, .error, .unavailable: return false
        }
    }

    /// Short line under the composer. It tells the user what the app is doing
    /// so a silent pause never looks like a hang.
    var statusLine: String {
        switch self {
        case .idle: return ""
        case .requestingPermission: return "Checking microphone access…"
        case .listening: return "Listening. Release to send."
        case .transcribing: return "Writing down what you said…"
        case .sending: return "Thinking…"
        case .speaking: return "Speaking. Tap the mic to stop."
        case .error(let message): return message
        case .unavailable(let message): return message
        }
    }

    /// True when the fix is a system permission and "Open Settings" helps.
    var needsSettings: Bool {
        if case .unavailable = self { return true }
        return false
    }
}

enum VoiceError: LocalizedError {
    case recognizerUnavailable
    case noAudioInput
    case audioSession(String)
    case engine(String)

    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "Speech recognition is not available right now."
        case .noAudioInput:
            return "No microphone input was found."
        case .audioSession(let detail):
            return "The audio session failed. \(detail)"
        case .engine(let detail):
            return "The microphone could not start. \(detail)"
        }
    }
}

enum VoicePermission {
    static func microphoneGranted() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }

    static func speechGranted() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        @unknown default:
            return false
        }
    }
}
