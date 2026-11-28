import SwiftUI

struct ConversationRow: View {
    let conversation: Conversation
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
        HStack(spacing: 14) {
            CartoonAvatar(seed: conversation.id, size: 54)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(conversation.displayTitle)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if conversation.isExecuting { WorkingBars() }
                    Spacer(minLength: 4)
                    Text(conversation.updatedDate.relativeShort)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textTertiary)
                }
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
            .frame(maxWidth: .infinity, alignment: .leading)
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
