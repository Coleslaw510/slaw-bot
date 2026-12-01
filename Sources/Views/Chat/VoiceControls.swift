import SwiftUI

/// The mic control. One button, one meaning: tap to talk, tap again to send.
/// While a reply is playing it becomes a stop-speaker button.
struct VoiceMicButton: View {
    let state: VoiceState
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var pulse = false

    private var isListening: Bool { state.isRecording }

    private var symbol: String {
        switch state {
        case .listening: return "mic.fill"
        case .speaking: return "speaker.slash.fill"
        case .transcribing, .sending: return "waveform"
        case .error: return "mic.slash"
        case .idle, .requestingPermission: return "mic"
        }
    }

    private var label: String {
        switch state {
        case .listening: return "Stop voice input"
        case .speaking: return "Stop speaking"
        case .transcribing: return "Transcribing"
        case .sending: return "Sending"
        case .error: return "Voice input unavailable"
        case .idle, .requestingPermission: return "Start voice input"
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isListening {
                    Circle()
                        .fill(Theme.accent.opacity(0.16))
                        .frame(width: 42, height: 42)
                        .scaleEffect(pulse ? 1.45 : 0.9)
                        .opacity(pulse ? 0 : 1)
                }
                Circle()
                    .fill(isListening ? Theme.accent : Theme.iconFill)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isListening ? Theme.backgroundTop : Theme.textPrimary)
            }
            .frame(width: 42, height: 42)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 0.5))
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityLabel(label)
        .accessibilityHint(isListening ? "Sends what you said to Slaw" : "Talk to Slaw")
        .onChange(of: isListening, initial: true) { _, listening in
            guard listening else {
                pulse = false
                return
            }
            pulse = false
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// Quiet status row above the composer. It shows the live transcript while
/// listening and a short line for every other state.
struct VoiceStatusStrip: View {
    let state: VoiceState
    let transcript: String

    var body: some View {
        let spoken = transcript.trimmed
        let line = state.showsTranscript && !spoken.isEmpty ? spoken : state.statusLine
        if !line.isEmpty {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(line)
                    .font(.system(size: 12))
                    .foregroundStyle(isError ? Theme.red : Theme.textSecondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .transition(.opacity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(line)
        }
    }

    private var isError: Bool {
        if case .error = state { return true }
        return false
    }

    private var icon: String {
        switch state {
        case .listening: return "mic.fill"
        case .speaking: return "speaker.wave.2.fill"
        case .transcribing, .sending: return "waveform"
        case .error: return "exclamationmark.circle"
        case .idle, .requestingPermission: return "mic"
        }
    }

    private var tint: Color {
        switch state {
        case .listening: return Theme.accent
        case .speaking: return Theme.teal
        case .error: return Theme.red
        case .transcribing, .sending, .idle, .requestingPermission: return Theme.textTertiary
        }
    }
}
