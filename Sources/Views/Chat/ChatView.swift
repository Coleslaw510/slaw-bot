import SwiftUI
import UIKit
@MainActor struct ChatView: View {
    @EnvironmentObject private var app: AppStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var chat: ChatStore
    @State private var draft = ""
    @State private var showClose = false
    @State private var showRename = false
    @State private var renameText = ""

    init(conversation: Conversation) {
        _chat = StateObject(wrappedValue: ChatStore(conversation: conversation))
    }

    var body: some View {
        ZStack {
            Theme.background
            timeline
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                ChatHeader(conversation: chat.conversation)
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Composer(
                text: $draft,
                isEnabled: chat.conversation.status.canChat,
                isSending: chat.isSending,
                placeholder: composerPlaceholder
            ) {
                let content = draft
                draft = ""
                chat.send(content)
            }
        }
        .task { @MainActor in
            chat.start(app: app)
        }
        .onDisappear { chat.stop() }
        .onChange(of: app.conversations.first(where: { $0.id == chat.conversation.id })) { _, updated in
            if let updated { chat.updateConversation(updated) }
        }
        .onChange(of: chat.failedText) { _, value in
            guard let value else { return }
            draft = draft.isEmpty ? value : value + "\n" + draft
            DispatchQueue.main.async { chat.failedText = nil }
        }
        .sheet(isPresented: $showClose) {
            CloseConversationSheet(conversation: chat.conversation) {
                try await app.close(chat.conversation)
                showClose = false
                dismiss()
            }
        }
        .alert("Rename conversation", isPresented: $showRename) {
            TextField("Conversation name", text: $renameText)
            Button("Save") { rename() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a name you will recognize.")
        }
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ChatBanners(
                        status: chat.conversation.status,
                        retryCount: chat.retryCount,
                        isLive: chat.isLive,
                        errorMessage: chat.errorMessage,
                        onResume: { Task { await chat.resume() } },
                        onRetry: { Task { await chat.reload() } },
                        onDismissError: { chat.errorMessage = nil }
                    )

                    if chat.isLoading && chat.timeline.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView().tint(Theme.accent)
                            Spacer()
                        }
                        .padding(.vertical, 50)
                    } else if chat.timeline.isEmpty {
                        EmptyStateView(
                            seed: chat.conversation.id,
                            title: "Say hello",
                            message: emptyMessage
                        )
                    }

                    ForEach(chat.timeline) { item in
                        row(item).id(item.id)
                    }

                    if chat.isWorking {
                        ThinkingIndicator().id("working")
                    }

                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.timeline.count) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: chat.isWorking) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: chat.isLoading) { _, loading in
                if !loading { scroll(proxy, animated: false) }
            }
            .onAppear { scroll(proxy, animated: false) }
        }
    }

    private var emptyMessage: String {
        switch chat.conversation.status {
        case .starting: return "The sandbox is starting. This usually takes a moment."
        case .paused: return "Resume the sandbox to start chatting."
        case .archived, .error: return "This sandbox is closed. Start a new conversation."
        case .running, .stopping, .unknown: return "This sandbox is warm and ready."
        }
    }

    private var composerPlaceholder: String {
        switch chat.conversation.status {
        case .starting: return "Sandbox is starting…"
        case .paused: return "Resume the sandbox to send"
        case .archived, .error: return "This sandbox is closed"
        case .stopping: return "Sandbox is stopping…"
        case .unknown: return "Sandbox unavailable"
        case .running: return "Message the agent…"
        }
    }

    @ViewBuilder
    private func row(_ item: TimelineItem) -> some View {
        switch item {
        case .message(let message):
            MessageBubble(message: message, avatarSeed: chat.conversation.id)
        case .tool(let tool):
            ToolRowView(item: tool)
        case .error(let error):
            ErrorBanner(message: error.text)
        }
    }

    private var menu: some View {
        Menu {
            if chat.conversation.status == .running {
                Button {
                    Task { await chat.pause() }
                } label: {
                    Label("Pause sandbox", systemImage: "pause.circle")
                }
            } else if chat.conversation.status == .paused {
                Button {
                    Task { await chat.resume() }
                } label: {
                    Label("Resume sandbox", systemImage: "play.circle")
                }
            }

            Button {
                Task { await chat.reload() }
            } label: {
                Label("Refresh conversation", systemImage: "arrow.clockwise")
            }

            Button {
                renameText = chat.conversation.displayTitle
                showRename = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }

            Button {
                UIPasteboard.general.string = chat.conversation.id
            } label: {
                Label("Copy conversation ID", systemImage: "doc.on.doc")
            }

            Divider()
            Button(role: .destructive) {
                showClose = true
            } label: {
                Label(
                    chat.conversation.status == .archived || chat.conversation.status == .unknown
                        ? "Delete conversation"
                        : "Close conversation",
                    systemImage: "trash"
                )
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private func rename() {
        let title = renameText.trimmed
        guard !title.isEmpty else { return }
        showRename = false
        Task {
            do {
                try await app.rename(chat.conversation, to: title)
                await chat.reload()
            } catch {
                chat.errorMessage = error.localizedDescription
            }
        }
    }
}
