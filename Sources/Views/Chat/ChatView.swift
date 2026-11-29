import SwiftUI
import UIKit
@MainActor struct ChatView: View {
    @EnvironmentObject private var app: AppStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var chat: ChatStore
    @State private var draft = ""
    @State private var attachments: [PendingAttachment] = []
    @State private var showClose = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var isPinnedToBottom = true
    @State private var forceScroll = 0
    @State private var showModelSheet = false
    @State private var profileName: String?

    init(conversation: Conversation) {
        _chat = StateObject(wrappedValue: ChatStore(conversation: conversation))
        _draft = State(initialValue: DraftStore.load(for: conversation.id))
        _profileName = State(initialValue: ConversationModelChoice.profile(for: conversation.id))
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
        .toolbar {
            ToolbarItem(placement: .principal) {
                ChatHeader(
                    conversation: chat.conversation,
                    activityLine: chat.activity.showsCard ? chat.activity.statusLine : ""
                )
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showModelSheet = true
                } label: {
                    ModelChip(model: currentModel)
                }
                .buttonStyle(PressableStyle())
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Composer(
                text: $draft,
                attachments: $attachments,
                isEnabled: chat.conversation.status.canChat,
                isSending: chat.isSending,
                placeholder: composerPlaceholder,
                onError: { chat.errorMessage = $0 }
            ) {
                let content = draft
                let files = attachments
                draft = ""
                attachments = []
                forceScroll += 1
                chat.send(content, attachments: files)
            }
        }
        .task { @MainActor in
            app.openChatId = chat.conversation.id
            markCurrentRead()
            chat.start(app: app)
        }
        .onChange(of: chat.timeline.last?.id) { _, _ in
            markCurrentRead()
        }
        .onChange(of: chat.conversation.updatedDate) { _, _ in
            markCurrentRead()
        }
        .onChange(of: chat.isWorking) { _, _ in
            markCurrentRead()
        }
        .onDisappear {
            DraftStore.save(draft, for: chat.conversation.id)
            markCurrentRead()
            if app.openChatId == chat.conversation.id { app.openChatId = nil }
            chat.stop()
        }
        .onChange(of: draft) { _, value in
            DraftStore.save(value, for: chat.conversation.id)
        }
        .onChange(of: app.conversations.first(where: { $0.id == chat.conversation.id })) { _, updated in
            if let updated { chat.updateConversation(updated) }
        }
        .onChange(of: chat.failedText) { _, value in
            guard let value else { return }
            draft = draft.isEmpty ? value : value + "\n" + draft
            DispatchQueue.main.async { chat.failedText = nil }
        }
        .onChange(of: chat.failedAttachments) { _, value in
            guard !value.isEmpty else { return }
            attachments = value
            DispatchQueue.main.async { chat.failedAttachments = [] }
        }
        .sheet(isPresented: $showModelSheet) {
            ConversationModelSheet(
                conversation: chat.conversation,
                selected: profileName
            ) { updated in
                profileName = ConversationModelChoice.profile(for: updated.id)
                chat.updateConversation(updated)
            }
            .environmentObject(app)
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
        ChatTimelineView(
            chat: chat,
            emptyMessage: emptyMessage,
            isPinnedToBottom: $isPinnedToBottom,
            forceScroll: forceScroll
        )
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
        case .running: return "Send message to \(shortName)"
        }
    }

    /// The profile chosen for this conversation, else what the server reports.
    private var currentModel: String {
        app.profile(named: profileName)?.model
            ?? chat.conversation.llmModel
            ?? app.activeModel
    }

    /// Uses the conversation name so the box reads like a chat thread.
    private var shortName: String {
        let name = chat.conversation.displayTitle.trimmed
        guard !name.isEmpty else { return "the agent" }
        return name.count > 20 ? String(name.prefix(19)) + "…" : name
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

    private func markCurrentRead() {
        app.unread.markRead(
            chat.conversation,
            preview: app.previews.preview(for: chat.conversation.id)
        )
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

