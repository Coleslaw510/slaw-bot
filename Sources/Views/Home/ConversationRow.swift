import SwiftUI

struct ConversationRow: View {
    let conversation: Conversation
    let preview: MessagePreview?
    let activityLine: String?
    let isUnread: Bool
    let onOpen: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onRename: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onOpen) { content.padding(15) }
                .buttonStyle(PressableStyle())
                .contentShape(Rectangle())
            menu.padding(.trailing, 8)
        }
        .card(radius: 26)
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 14) {
            AvatarImage(
                seed: conversation.id,
                initials: conversation.displayTitle,
                size: 44
            )
            VStack(alignment: .leading, spacing: 4) {
                header
                subtitle
                meta
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if isUnread {
                Circle()
                    .fill(Theme.textPrimary)
                    .frame(width: 6, height: 6)
            }
            Text(conversation.displayTitle)
                .font(.system(size: 15.5, weight: isUnread ? .semibold : .medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            if activityLine?.isEmpty == false { WorkingBars() }
            Spacer(minLength: 4)
            Text(conversation.updatedDate.relativeShort)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var subtitle: some View {
        Text(subtitleText)
            .font(.system(size: 13))
            .foregroundStyle(isUnread || activityLine != nil ? Theme.textSecondary : Theme.textTertiary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitleText: String {
        if let activityLine, !activityLine.isEmpty { return activityLine }
        if let preview {
            return preview.isUser ? "You: \(preview.singleLine)" : preview.singleLine
        }
        return conversation.status.label
    }

    private var meta: some View {
        HStack(spacing: 6) {
            StatusDot(status: conversation.status, size: 5, pulse: true)
            Text(conversation.status.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.statusColor(conversation.status))
            Text("·")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
            Text(conversation.displayModel)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
    }

    private var menu: some View {
        Menu {
            if conversation.status == .running {
                Button { onPause() } label: { Label("Pause sandbox", systemImage: "pause") }
            } else if conversation.status == .paused {
                Button { onResume() } label: { Label("Resume sandbox", systemImage: "play") }
            }
            Button { onRename() } label: { Label("Rename", systemImage: "pencil") }
            Button { onCopy() } label: { Label("Copy ID", systemImage: "doc.on.doc") }
            Button(role: .destructive) { onClose() } label: {
                Label(
                    conversation.status == .archived || conversation.status == .unknown
                        ? "Delete"
                        : "Close",
                    systemImage: "trash"
                )
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Conversation actions")
    }
}

struct WorkingBars: View {
    @State private var tall = false

    var body: some View {
        HStack(alignment: .center, spacing: 2.4) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Theme.textSecondary)
                    .frame(width: 2, height: tall ? 9 : 3)
                    .animation(
                        .easeInOut(duration: 0.48)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.14),
                        value: tall
                    )
            }
        }
        .frame(width: 12, height: 10)
        .onAppear { tall = true }
    }
}
