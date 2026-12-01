import SwiftUI

/// The call buttons and the start/retry paths. Split from `CallView.swift` so
/// both files stay under the line limit.
extension CallView {
    // MARK: - Controls

    var controls: some View {
        HStack(spacing: 26) {
            roundControl(
                symbol: session.state.muted ? "mic.slash.fill" : "mic.fill",
                title: session.state.muted ? "Unmute" : "Mute",
                tint: session.state.muted ? Theme.textPrimary : Theme.textSecondary,
                fill: session.state.muted ? Theme.chipFill : Theme.iconFill,
                enabled: session.state.isActive,
                hint: session.state.muted
                    ? "Turns the microphone back on"
                    : "Stops the microphone but stays on the call",
                action: session.toggleMute
            )
            roundControl(
                symbol: "phone.down.fill",
                title: session.state.isActive ? "End call" : "Close",
                tint: Theme.backgroundTop,
                fill: Theme.red,
                enabled: true,
                hint: "Ends the call and returns to text chat",
                action: hangUp
            )
            roundControl(
                symbol: "text.bubble",
                title: "Text chat",
                tint: Theme.textSecondary,
                fill: Theme.iconFill,
                enabled: true,
                hint: "Ends the call and returns to the text chat",
                action: onClose
            )
        }
    }

    private func roundControl(
        symbol: String,
        title: String,
        tint: Color,
        fill: Color,
        enabled: Bool,
        hint: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(fill).frame(width: 64, height: 64)
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    // The circle stays fixed so the row never jumps; the label
                    // wraps and grows with Dynamic Type instead of clipping.
                    .frame(minWidth: 64, maxWidth: 96)
            }
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    /// End, then leave call mode. Returning to text chat is always available.
    func hangUp() {
        if session.state.isActive {
            session.hangUp()
        }
        onClose()
    }

    func startIfNeeded() async {
        guard session.state.phase == .inactive else { return }
        await session.start()
    }
}
