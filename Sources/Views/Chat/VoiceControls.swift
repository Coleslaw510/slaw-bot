import Foundation
import SwiftUI
import UIKit

/// The mic control. Hold to talk, let go to send. While a reply plays the same
/// button stops the speaker. A press that slides off the button is cancelled,
/// so a finger that leaves never sends a half sentence.
struct VoiceMicButton: View {
    let state: VoiceState
    var isEnabled: Bool = true
    /// Finger down.
    let onPressBegan: () -> Void
    /// Finger up, with how long the press lasted in seconds.
    let onPressEnded: (TimeInterval) -> Void
    /// Finger slid off the button or the view went away mid-press.
    var onPressCancelled: () -> Void = {}
    /// VoiceOver or Switch Control activation has no hold, so it toggles.
    let onToggle: () -> Void

    @State private var pulse = false
    @State private var pressedAt: Date?
    @State private var sliding = false

    private var isListening: Bool { state.isRecording }

    private var symbol: String {
        switch state {
        case .listening: return "mic.fill"
        case .speaking: return "speaker.slash.fill"
        case .transcribing, .sending: return "waveform"
        case .error, .unavailable: return "mic.slash"
        case .idle, .requestingPermission: return "mic"
        }
    }

    private var label: String {
        switch state {
        case .listening: return "Stop and send"
        case .speaking: return "Stop speaking"
        case .transcribing: return "Transcribing"
        case .sending: return "Sending"
        case .error: return "Voice input unavailable"
        case .unavailable: return "Voice needs permission"
        case .idle, .requestingPermission: return "Hold to talk"
        }
    }

    private var hint: String {
        switch state {
        case .listening: return "Let go to send"
        case .speaking: return "Stops the spoken reply"
        case .transcribing, .sending: return "Please wait"
        case .error: return "Voice input is not available. You can still type."
        case .unavailable: return "Open Settings to allow the microphone and speech recognition"
        case .idle, .requestingPermission: return "Hold while you speak"
        }
    }

    var body: some View {
        face
            .scaleEffect(pressedAt == nil ? 1 : 0.96)
            .animation(.easeOut(duration: 0.12), value: pressedAt == nil)
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.5)
            .gesture(press, including: isEnabled ? .all : .none)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if isEnabled { onToggle() } }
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
            .onDisappear { endPress(cancelled: true) }
    }

    private var face: some View {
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

    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if pressedAt == nil {
                    pressedAt = Date()
                    sliding = false
                    onPressBegan()
                }
                let movedX = value.translation.width
                let movedY = value.translation.height
                let moved = (movedX * movedX + movedY * movedY).squareRoot()
                if moved > 60, !sliding {
                    // Cancel the moment the finger leaves the button so the
                    // microphone does not keep running while it is far away.
                    sliding = true
                    onPressCancelled()
                }
            }
            .onEnded { _ in endPress(cancelled: false) }
    }

    private func endPress(cancelled: Bool) {
        guard let start = pressedAt else { return }
        let held = Date().timeIntervalSince(start)
        pressedAt = nil
        if cancelled || sliding {
            // A slide already cancelled the press from `onChanged`.
            let wasSliding = sliding
            sliding = false
            if cancelled, !wasSliding { onPressCancelled() }
            return
        }
        onPressEnded(held)
    }
}

/// Quiet status row above the composer. It shows the live transcript while
/// listening and a short line for every other state. A permission block adds a
/// shortcut to Settings so the user does not have to hunt for it.
struct VoiceStatusStrip: View {
    let state: VoiceState
    let transcript: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(line)
            }
            if state.needsSettings {
                Button {
                    openSettings()
                } label: {
                    Label("Open Settings", systemImage: "gearshape")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, 4)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private var isError: Bool {
        switch state {
        case .error, .unavailable: return true
        default: return false
        }
    }

    private var icon: String {
        switch state {
        case .listening: return "mic.fill"
        case .speaking: return "speaker.wave.2.fill"
        case .transcribing, .sending: return "waveform"
        case .error: return "exclamationmark.circle"
        case .unavailable: return "lock.circle"
        case .idle, .requestingPermission: return "mic"
        }
    }

    private var tint: Color {
        switch state {
        case .listening: return Theme.accent
        case .speaking: return Theme.teal
        case .error, .unavailable: return Theme.red
        case .transcribing, .sending, .idle, .requestingPermission: return Theme.textTertiary
        }
    }
}
