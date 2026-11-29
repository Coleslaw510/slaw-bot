import SwiftUI

struct StatusDot: View {
    let status: RuntimeStatus
    var size: CGFloat = 8
    var pulse: Bool = false

    @State private var expanded = false

    var body: some View {
        ZStack {
            if pulse && status == .running {
                Circle()
                    .fill(Theme.green.opacity(0.22))
                    .frame(width: size * 2.6, height: size * 2.6)
                    .scaleEffect(expanded ? 1 : 0.35)
                    .opacity(expanded ? 0 : 1)
            }
            Circle()
                .fill(Theme.statusColor(status))
                .frame(width: size, height: size)
        }
        .onAppear {
            guard pulse, status == .running else { return }
            withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) {
                expanded = true
            }
        }
    }
}

struct StatusPill: View {
    let status: RuntimeStatus
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(status: status, size: compact ? 5 : 6)
            Text(status.label)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, compact ? 9 : 11)
        .padding(.vertical, compact ? 4 : 6)
        .glassCapsule()
    }
}

struct TagChip: View {
    let text: String
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon).font(.system(size: 10, weight: .regular))
            }
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassCapsule()
    }
}

struct IconButton: View {
    let systemName: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 42, height: 42)
                .background {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(Theme.iconFill)
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.32), .white.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
        }
        .buttonStyle(PressableStyle())
    }
}

struct EmptyStateView: View {
    var seed: String = "slawbot"
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            GlassAvatar(seed: seed, symbol: "sparkles", size: 72)
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.backgroundTop)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.vertical, 44)
        .frame(maxWidth: .infinity)
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let content: () -> Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            content()
        }
        .padding(16)
        .card(radius: 26)
    }
}

struct ErrorBanner: View {
    let message: String
    var retryTitle: String? = nil
    var retry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Theme.red)
                .font(.system(size: 14, weight: .regular))
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let retryTitle, let retry {
                Button(retryTitle, action: retry)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.red.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.red.opacity(0.16), lineWidth: 1)
                )
        )
    }
}

struct DotField: View {
    let text: String
    var isFocused: Bool = false
    var placeholder: String = ""

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Theme.textTertiary)
            Text(text.isEmpty ? placeholder : text)
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(text.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
