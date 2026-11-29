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
        HStack(spacing: 4) {
            Button(action: onOpen) { content.padding(14) }
                .buttonStyle(PressableStyle())
                .contentShape(Rectangle())
            menu.padding(.trailing, 10)
        }
        .card(radius: 22)
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 14) {
            AvatarImage(seed: conversation.id, size: 54)
            VStack(alignment: .leading, spacing: 5) {
                header
                subtitle
                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(conversation.displayTitle)
                .font(.system(size: 16, weight: isUnread ? .bold : .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            if activityLine?.isEmpty == false { WorkingBars() }
            Spacer(minLength: 4)
            Text(conversation.updatedDate.relativeShort)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(isUnread ? Theme.blue : Theme.textTertiary)
        }
    }

    private var subtitle: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(subtitleText)
                .font(.system(size: 13.5, weight: isUnread || activityLine != nil ? .medium : .regular))
                .foregroundStyle(isUnread || activityLine != nil ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            if isUnread {
                Text("New")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.blue))
                    .accessibilityLabel("Unread")
            }
        }
    }

    private var subtitleText: String {
        if let activityLine, !activityLine.isEmpty { return activityLine }
        if let preview {
            return preview.isUser ? "You: \(preview.singleLine)" : preview.singleLine
        }
        return conversation.status.label
    }

    private var footer: some View {
        HStack(spacing: 6) {
            StatusDot(status: conversation.status, size: 6, pulse: true)
            Text(conversation.status.label)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.statusColor(conversation.status))
            Text("·")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            Text(conversation.displayModel)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }

    private var menu: some View {
        Menu {
            if conversation.status == .running {
                Button { onPause() } label: { Label("Pause sandbox", systemImage: "pause.circle") }
            } else if conversation.status == .paused {
                Button { onResume() } label: { Label("Resume sandbox", systemImage: "play.circle") }
            }
            Button { onRename() } label: { Label("Rename", systemImage: "pencil") }
            Button { onCopy() } label: { Label("Copy conversation ID", systemImage: "doc.on.doc") }
            Button(role: .destructive) { onClose() } label: {
                Label(
                    conversation.status == .archived || conversation.status == .unknown
                        ? "Delete conversation"
                        : "Close conversation",
                    systemImage: "trash"
                )
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 34, height: 44)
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
                    .fill(Theme.green)
                    .frame(width: 2.5, height: tall ? 10 : 4)
                    .animation(
                        .easeInOut(duration: 0.48)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.14),
                        value: tall
                    )
            }
        }
        .frame(width: 14, height: 12)
        .onAppear { tall = true }
    }
}
