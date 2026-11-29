import SwiftUI
import UIKit

struct SettingsField: View {
    let label: String
    let placeholder: String
    @Binding var text: String

    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var footer: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(Theme.textTertiary)

            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                        .textContentType(.password)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .font(.system(size: 13.5, design: .monospaced))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .glassField(radius: 14)

            if let footer {
                Text(footer)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsActionButton: View {
    let title: String
    var systemImage: String? = nil
    var prominent: Bool = false
    var destructive: Bool = false
    var isLoading: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isLoading {
                    ProgressView()
                        .tint(prominent ? Theme.backgroundTop : Theme.textPrimary)
                        .scaleEffect(0.75)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .regular))
                }
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background {
                if prominent {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent)
                } else if destructive {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.red.opacity(0.1))
                }
            }
            .glassRounded(14)
        }
        .buttonStyle(PressableStyle())
        .disabled(isLoading)
    }

    private var foreground: Color {
        if prominent { return Theme.backgroundTop }
        if destructive { return Theme.red }
        return Theme.textPrimary
    }
}

struct SettingsInfoRow: View {
    let label: String
    let value: String
    var accent: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(accent ? Theme.textPrimary : Theme.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct SettingsLinkRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 30, height: 30)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            if let value {
                Text(value)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

struct SettingsStatusLine: View {
    let message: String
    var success: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: success ? "checkmark.circle" : "info.circle")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(success ? Theme.green : Theme.textSecondary)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(success ? Theme.green : Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
