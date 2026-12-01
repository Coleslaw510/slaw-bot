import SwiftUI

/// Swatches for the color of your own message bubbles. The send button uses the
/// same color, so the two always match. "Ink" is the monochrome default.
struct BubbleColorCard: View {
    @Binding var color: ChatBubbleColor

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        SectionCard(
            title: "Chat bubbles",
            subtitle: "Pick the color of the messages you send."
        ) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(ChatBubbleColor.allCases) { option in
                    swatch(option)
                }
            }
        }
    }

    private func swatch(_ option: ChatBubbleColor) -> some View {
        let selected = color == option
        return Button {
            color = option
        } label: {
            HStack(spacing: 9) {
                Circle()
                    .fill(option.fill)
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle().strokeBorder(
                            selected ? option.text.opacity(0.9) : Theme.stroke,
                            lineWidth: selected ? 2 : 0.5
                        )
                    )
                Text(option.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.12) : Theme.fieldFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(selected ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A live preview of one sent message in the chosen color.
struct BubbleColorPreview: View {
    let color: ChatBubbleColor

    var body: some View {
        HStack {
            Spacer(minLength: 40)
            Text("This is how your messages will look.")
                .font(.system(size: 13.5))
                .foregroundStyle(color.text)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(color.fill)
                )
        }
        .padding(.top, 2)
    }
}
