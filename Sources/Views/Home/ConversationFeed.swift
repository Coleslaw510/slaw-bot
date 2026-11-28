import SwiftUI

struct ConversationFeed: View {
    @ObservedObject var previews: PreviewStore
    @ObservedObject var unread: UnreadStore

    let query: String
    let active: [Conversation]
    let past: [Conversation]
    let isLoading: Bool
    let hasConversations: Bool

    let onOpen: (Conversation) -> Void
    let onNew: () -> Void
    let onClearSearch: () -> Void
    let onPause: (Conversation) -> Void
    let onResume: (Conversation) -> Void
    let onRename: (Conversation) -> Void
    let onCopy: (Conversation) -> Void
    let onClose: (Conversation) -> Void

    @State private var showArchived = false

    private var archived: [Conversation] {
        past.filter { $0.status == .archived || $0.status == .unknown }
    }

    private var visiblePast: [Conversation] {
        showArchived ? past : past.filter { $0.status != .archived && $0.status != .unknown }
    }

    @ViewBuilder
    var body: some View {
        if isLoading && !hasConversations {
            VStack(spacing: 14) {
                ProgressView().tint(Theme.accent)
                Text("Connecting to your server")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        } else if active.isEmpty && past.isEmpty {
            EmptyStateView(
                seed: "hands-empty-state",
                title: query.isEmpty ? "No conversations yet" : "Nothing matches",
                message: query.isEmpty
                    ? "Start a conversation and a little friend will appear here."
                    : "Try a different name or model.",
                actionTitle: query.isEmpty ? "New conversation" : "Clear search"
            ) {
                if query.isEmpty { onNew() } else { onClearSearch() }
            }
        } else {
            if active.isEmpty && visiblePast.isEmpty {
                EmptyStateView(
                    seed: "hands-no-active",
                    title: query.isEmpty ? "No active conversations" : "Nothing matches",
                    message: query.isEmpty
                        ? "Start a new one, or show the archive below."
                        : "Try a different name or model.",
                    actionTitle: query.isEmpty ? "New conversation" : "Clear search"
                ) {
                    if query.isEmpty { onNew() } else { onClearSearch() }
                }
            } else {
                if !active.isEmpty {
                    section(title: "Active", count: active.count)
                    ForEach(active) { conversation in
                        row(conversation)
                    }
                }
                if !visiblePast.isEmpty {
                    section(title: "Recent", count: visiblePast.count)
                    ForEach(visiblePast) { conversation in
                        row(conversation)
                    }
                }
            }
            if !archived.isEmpty {
                archiveToggle
            }
        }
    }

    private var archiveToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { showArchived.toggle() }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "archivebox")
                Text(showArchived ? "Hide archived" : "Show archived (\(archived.count))")
                Image(systemName: showArchived ? "chevron.up" : "chevron.down")
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Theme.fieldFill))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private func section(title: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(Theme.textTertiary)
            Text("\(count)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.fieldFill))
            Spacer()
        }
        .padding(.top, 4)
    }

    private func row(_ conversation: Conversation) -> some View {
        ConversationRow(
            conversation: conversation,
            preview: previews.preview(for: conversation.id),
            isUnread: unread.isUnread(conversation),
            onOpen: { onOpen(conversation) },
            onPause: { onPause(conversation) },
            onResume: { onResume(conversation) },
            onRename: { onRename(conversation) },
            onCopy: { onCopy(conversation) },
            onClose: { onClose(conversation) }
        )
    }
}
