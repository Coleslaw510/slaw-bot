import SwiftUI

struct DeepInfraChip: View {
    let title: String
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "bolt.horizontal")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
                if isLoading {
                    ProgressView()
                        .tint(Theme.textSecondary)
                        .scaleEffect(0.6)
                } else {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .glassCapsule()
        }
        .buttonStyle(PressableStyle())
    }
}
