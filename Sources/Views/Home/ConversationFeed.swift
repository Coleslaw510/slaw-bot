import SwiftUI

enum ConversationFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case working = "Working"
    case unread = "New"

    var id: String { rawValue }
}

struct ConversationFeed: View {
    @ObservedObject var previews: PreviewStore
    @ObservedObject var unread: UnreadStore
    @ObservedObject var activity: ActivityStore

    let query: String
    let refreshError: String?
    let hasOlder: Bool
    let onLoadOlder: () -> Void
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
    @State private var filter: ConversationFilter = .all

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
            filterBar
            if let refreshError {
                ErrorBanner(message: refreshError)
            }
            if filter != .all {
                filteredList
            } else if active.isEmpty && visiblePast.isEmpty {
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
            if hasOlder { olderButton }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(ConversationFilter.allCases) { item in
                Button {
                    filter = item
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(filter == item ? Theme.backgroundTop : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(filter == item ? Theme.accent : Theme.fieldFill))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var filteredList: some View {
        let rows = filteredRows
        if rows.isEmpty {
            EmptyStateView(
                seed: "hands-filter",
                title: filter == .unread ? "No new messages" : "Nothing in progress",
                message: filter == .unread
                    ? "A blue New badge shows up when a run finishes or changes while you are away."
                    : "Running conversations will collect here."
            )
        } else {
            section(title: filter.rawValue, count: rows.count)
            ForEach(rows) { conversation in
                row(conversation)
            }
        }
    }

    private var filteredRows: [Conversation] {
        let all = active + past
        switch filter {
        case .all: return all
        case .working: return all.filter { $0.isExecuting || $0.status == .starting }
        case .unread: return all.filter { unread.isUnread($0, preview: previews.preview(for: $0.id)) }
        }
    }

    private var olderButton: some View {
        Button(action: onLoadOlder) {
            Text("Load older conversations")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Theme.fieldFill))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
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
            activityLine: activity.line(for: conversation.id),
            isUnread: unread.isUnread(conversation, preview: previews.preview(for: conversation.id)),
            onOpen: { onOpen(conversation) },
            onPause: { onPause(conversation) },
            onResume: { onResume(conversation) },
            onRename: { onRename(conversation) },
            onCopy: { onCopy(conversation) },
            onClose: { onClose(conversation) }
        )
    }
}
