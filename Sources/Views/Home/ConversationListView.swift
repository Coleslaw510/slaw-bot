import SwiftUI
import UIKit

@MainActor struct ConversationListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var path: [Conversation] = []
    @State private var query = ""
    @State private var showSettings = false
    @State private var showNew = false
    @State private var deleteTarget: Conversation?
    @State private var renameTarget: Conversation?
    @State private var renameText = ""
    @State private var actionError: String?
    @StateObject private var deepseek = DeepSeekStore()
    @State private var showBalance = false

    private var filtered: [Conversation] {
        guard !query.trimmed.isEmpty else { return store.conversations }
        return store.conversations.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query)
                || $0.displayModel.localizedCaseInsensitiveContains(query)
        }
    }

    private var active: [Conversation] { filtered.filter { $0.status.isActive } }
    private var past: [Conversation] { filtered.filter { !$0.status.isActive } }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.background
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ConversationHeader(
                            unread: store.unread,
                            previews: store.previews,
                            conversations: store.conversations,
                            reachable: store.isReachable,
                            host: hostLabel,
                            balanceTitle: balanceTitle,
                            isBalanceLoading: deepseek.isLoading,
                            onBalance: { showBalance = true },
                            onSettings: { showSettings = true }
                        )
                        searchField
                        if let error = store.lastError, store.conversations.isEmpty {
                            ErrorBanner(message: error, retryTitle: "Retry") {
                                Task { await store.refresh() }
                            }
                        }
                        feed
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                }
                .refreshable { await store.refresh() }
                .safeAreaInset(edge: .bottom, spacing: 0) { newConversationBar }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Conversation.self) { conversation in
                ChatView(conversation: conversation)
            }
        }
        .task { @MainActor in
            store.start()
            await deepseek.refreshIfNeeded()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showBalance) {
            DeepSeekBalanceSheet().environmentObject(deepseek)
        }
        .sheet(isPresented: $showNew) {
            NewConversationView { conversation in
                path.append(conversation)
            }
            .environmentObject(store)
        }
        .sheet(item: $deleteTarget) { target in
            CloseConversationSheet(conversation: target) {
                try await store.close(target)
            }
        }
        .alert("Rename conversation", isPresented: renamePresented) {
            TextField("Conversation name", text: $renameText)
            Button("Save") { rename() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a name you will recognize.")
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField("Search conversations", text: $query)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.fieldFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
    }

    private var feed: some View {
        ConversationFeed(
            previews: store.previews,
            unread: store.unread,
            activity: store.activity,
            query: query,
            refreshError: store.conversations.isEmpty ? nil : store.lastError,
            hasOlder: store.olderPageId != nil,
            onLoadOlder: { Task { await store.loadOlder() } },
            active: active,
            past: past,
            isLoading: store.isLoading,
            hasConversations: !store.conversations.isEmpty,
            onOpen: { path.append($0) },
            onNew: { showNew = true },
            onClearSearch: { query = "" },
            onPause: { conversation in
                Task { await perform { try await store.pause(conversation) } }
            },
            onResume: { conversation in
                Task { await perform { try await store.resume(conversation) } }
            },
            onRename: { conversation in
                renameTarget = conversation
                renameText = conversation.displayTitle
            },
            onCopy: { conversation in
                UIPasteboard.general.string = conversation.id
            },
            onClose: { conversation in
                deleteTarget = conversation
            }
        )
    }

    private var newConversationBar: some View {
        HStack {
            Spacer()
            Button {
                showNew = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                    Text("New conversation")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Theme.backgroundTop)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: [Theme.accent, Theme.accentWarm],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                )
                .shadow(color: Theme.accent.opacity(0.35), radius: 18, x: 0, y: 8)
            }
            .buttonStyle(PressableStyle())
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [Theme.backgroundBottom.opacity(0), Theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var balanceTitle: String {
        guard deepseek.hasKey, let headline = deepseek.headline else { return "DeepSeek balance" }
        return headline
    }

    private var hostLabel: String {
        guard let url = store.baseURL else { return "no server" }
        if let port = url.port {
            return "\(url.host ?? ""):\(port)"
        }
        return url.host ?? store.serverURL
    }

    private var renamePresented: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )
    }

    private func rename() {
        guard let target = renameTarget else { return }
        let title = renameText.trimmed
        renameTarget = nil
        guard !title.isEmpty else { return }
        Task { await perform { try await store.rename(target, to: title) } }
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
        } catch {
            actionError = error.localizedDescription
        }
    }
}
