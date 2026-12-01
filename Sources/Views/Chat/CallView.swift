import SwiftUI

/// Full-screen call surface: who you are talking to, how long, and what the
/// call is doing. It is a VoIP-style in-app call, not a cellular call.
@MainActor
struct CallView: View {
    let session: CallSession
    /// Leaves call mode and returns to text chat.
    var onClose: () -> Void
    /// Opens iOS Settings after a denied permission.
    var onOpenSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Drives the elapsed-time text once a call connects.
    @State private var now = Date()

    var body: some View {
        ZStack {
            Theme.background
            // Scrolls so large Dynamic Type sizes are never clipped, and still
            // fills the screen at the default size.
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        Spacer(minLength: 12)
                        identity
                        Spacer(minLength: 12)
                        caption
                            .padding(.horizontal, 28)
                        Spacer(minLength: 16)
                        controls
                            .padding(.horizontal, 28)
                            .padding(.bottom, 28)
                    }
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .task { await startIfNeeded() }
        .task(id: session.state.isActive) { await runClock() }
        .onDisappear {
            // The cover can go away without a tap. Never leave the call up.
            if session.state.isActive { session.teardown(.interrupted) }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text("Slaw Bot Call")
                .font(.caption.weight(.semibold))
                .tracking(1.1)
                .foregroundStyle(Theme.textTertiary)
            Spacer()
            if session.state.isActive {
                Text(CallStateMachine.duration(elapsed))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityLabel("Call duration \(spokenDuration)")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
    }

    private var elapsed: TimeInterval {
        session.coordinator.state.elapsed(at: now)
    }

    /// Ticks once a second while the call is up, and stops otherwise.
    private func runClock() async {
        now = Date()
        guard session.state.isActive else { return }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, session.state.isActive else { return }
            now = Date()
        }
    }

    private var spokenDuration: String {
        let total = Int(elapsed)
        return "\(total / 60) minutes \(total % 60) seconds"
    }

    // MARK: - Identity

    private var identity: some View {
        VStack(spacing: 14) {
            Button {
                session.bargeIn()
            } label: {
                AvatarImage(seed: "Slaw Bot", initials: "S", size: 96)
            }
            .buttonStyle(PressableStyle())
            .disabled(session.state.phase != .speaking)
            .accessibilityLabel("Slaw Bot")
            .accessibilityHint(
                session.state.phase == .speaking
                    ? "Double tap to interrupt the reply"
                    : "Slaw is your assistant"
            )

            Text("Slaw Bot")
                .font(.title.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)

            statusPill
        }
    }

    private var statusPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusTint)
                .frame(width: 7, height: 7)
                .opacity(pulses ? 0.35 : 1)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                    value: pulses
                )
            Text(statusText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(Capsule().fill(Theme.chipFill))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Call status: \(statusText)")
    }

    private var statusText: String {
        switch session.state.phase {
        case .inactive: return "Ready"
        case .connecting: return "Connecting…"
        case .listening: return session.liveTranscript.isEmpty ? "Listening" : "Listening…"
        case .muted: return "Muted"
        case .thinking: return "Thinking…"
        case .speaking: return "Speaking"
        case .ended: return session.state.endReason?.message ?? "Call ended"
        }
    }

    private var statusTint: Color {
        switch session.state.phase {
        case .listening: return Theme.green
        case .thinking, .speaking: return Theme.amber
        case .muted: return Theme.textTertiary
        case .ended: return Theme.red
        default: return Theme.textTertiary
        }
    }

    private var pulses: Bool {
        session.state.phase == .listening || session.state.phase == .speaking
    }

    // MARK: - Caption

    @ViewBuilder
    private var caption: some View {
        if !session.liveTranscript.isEmpty {
            Text(session.liveTranscript)
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .accessibilityLabel("You said \(session.liveTranscript)")
        } else if let reason = session.state.endReason, !session.state.isActive {
            VStack(spacing: 12) {
                Text(reason.message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                if reason.needsSettings {
                    SettingsActionButton(title: "Open Settings", systemImage: "gearshape") {
                        onOpenSettings()
                    }
                } else if reason.offersRetry {
                    // Retry tears the failed call down first, so it always
                    // starts with a fresh UUID and a fresh transaction.
                    SettingsActionButton(title: "Try again", systemImage: "arrow.clockwise") {
                        Task { await session.retry() }
                    }
                }
            }
        } else {
            Text("Speak normally. Slaw listens, answers, and listens again. You can talk over any reply.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
        }
    }
}
