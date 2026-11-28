import SwiftUI

struct AppearanceCard: View {
    @Binding var mode: AppearanceMode

    var body: some View {
        SectionCard(title: "Appearance", subtitle: "Follow the system or choose a theme.") {
            HStack(spacing: 8) {
                ForEach(AppearanceMode.allCases) { option in
                    Button {
                        mode = option
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: option.symbol)
                                .font(.system(size: 15, weight: .semibold))
                            Text(option.title)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(mode == option ? Theme.accent : Theme.textSecondary)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(mode == option ? Theme.accent.opacity(0.14) : Theme.fieldFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(
                                            mode == option ? Theme.accent.opacity(0.5) : Theme.stroke,
                                            lineWidth: 1
                                        )
                                )
                        )
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }
}
