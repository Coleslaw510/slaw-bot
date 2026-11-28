import SwiftUI

struct Composer: View {
    @Binding var text: String
    let isEnabled: Bool
    let isSending: Bool
    let placeholder: String
    let onSend: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .font(.system(size: 15.5))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1...6)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                )
                .focused($focused)
                .disabled(!isEnabled)
                .submitLabel(.send)
                .onSubmit(sendIfPossible)

            Button(action: sendIfPossible) {
                ZStack {
                    Circle().fill(canSend ? Theme.accent : Color.white.opacity(0.08))
                    if isSending {
                        ProgressView()
                            .tint(Theme.backgroundTop)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(canSend ? Theme.backgroundTop : Theme.textTertiary)
                    }
                }
                .frame(width: 42, height: 42)
            }
            .buttonStyle(PressableStyle())
            .disabled(!canSend)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [Theme.backgroundBottom.opacity(0.6), Theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var canSend: Bool {
        isEnabled && !text.trimmed.isEmpty && !isSending
    }

    private func sendIfPossible() {
        guard canSend else { return }
        focused = false
        onSend()
    }
}
