import SwiftUI
import UIKit
@MainActor struct ChatView: View {
    @EnvironmentObject var app: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @StateObject var chat: ChatStore
    @State var draft = ""
    @State var attachments: [PendingAttachment] = []
    @State var showClose = false
    @State var showRename = false
    @State var renameText = ""
    @State var isPinnedToBottom = true
    @State var forceScroll = 0
    @State var showModelSheet = false
    @State var profileName: String?
    @State var voice = VoiceSession()
    /// Built only when a call starts, so opening a chat never allocates a
    /// synthesizer or a CallKit provider.
    @State var call: CallSession?
    @State var showCall = false

    init(conversation: Conversation) {
        _chat = StateObject(wrappedValue: ChatStore(conversation: conversation))
        _draft = State(initialValue: DraftStore.load(for: conversation.id))
        _profileName = State(initialValue: ConversationModelChoice.profile(for: conversation.id))
    }

    /// The screen is built in layers. One long modifier chain made the Swift
    /// type checker time out, so each layer is its own small expression.
    var body: some View {
        screen.modifier(
            CallModeLifecycle(
                session: call,
                isPresented: $showCall,
                scenePhase: scenePhase,
                onRecoverUnsent: recoverUnsentCall,
                onEnd: endCall,
                onClose: closeCall,
                onOpenSettings: openSettings
            )
        )
    }

    private var screen: some View {
        responding(lifecycle(presenting(composed(chrome(base)))))
    }

    private var base: some View {
        ZStack {
            Theme.background
            timeline
        }
    }

    private func chrome<V: View>(_ content: V) -> some View {
        content
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { toolbarContent }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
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
        ToolbarItem(placement: .topBarTrailing) { callButton }
        ToolbarItem(placement: .topBarTrailing) { menu }
    }

    private func composed<V: View>(_ content: V) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) { composerBar }
    }

    private var composerBar: some View {
        Composer(
            text: $draft,
            attachments: $attachments,
            isEnabled: chat.conversation.status.canChat,
            isSending: chat.isSending,
            placeholder: composerPlaceholder,
            voiceState: voice.state,
            voiceTranscript: voice.liveTranscript,
            onError: { chat.errorMessage = $0 },
            onVoicePress: { voice.pressBegan() },
            onVoiceRelease: { held in voice.pressEnded(held: held) },
            onVoiceCancel: { voice.pressCancelled() },
            onVoiceToggle: { Task { await voice.toggle() } }
        ) {
            let content = draft
            let files = attachments
            draft = ""
            attachments = []
            forceScroll += 1
            chat.send(content, attachments: files)
        }
    }

    private func lifecycle<V: View>(_ content: V) -> some View {
        content
            .task { @MainActor in
                app.openChatId = chat.conversation.id
                markCurrentRead()
                chat.start(app: app)
                configureVoice()
            }
            .onDisappear {
                DraftStore.save(draft, for: chat.conversation.id)
                markCurrentRead()
                if app.openChatId == chat.conversation.id { app.openChatId = nil }
                voice.cancel()
                releaseCall()
                chat.stop()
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
    }

    private func responding<V: View>(_ content: V) -> some View {
        content
            .onChange(of: draft) { _, value in
                DraftStore.save(value, for: chat.conversation.id)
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
            .onChange(of: voice.unsentTranscript) { _, value in
                guard value != nil else { return }
                recoverUnsentVoice()
            }
            .onChange(of: scenePhase) { _, phase in
                recoverHeldVoice(in: phase)
            }
    }

    private func presenting<V: View>(_ content: V) -> some View {
        content
            .sheet(isPresented: $showModelSheet) { modelSheet }
            .sheet(isPresented: $showClose) { closeSheet }
            .alert("Rename conversation", isPresented: $showRename) {
                TextField("Conversation name", text: $renameText)
                Button("Save") { rename() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Choose a name you will recognize.")
            }
    }

    private var modelSheet: some View {
        ConversationModelSheet(
            conversation: chat.conversation,
            selected: profileName
        ) { updated in
            profileName = ConversationModelChoice.profile(for: updated.id)
            chat.updateConversation(updated)
        }
        .environmentObject(app)
    }

    private var closeSheet: some View {
        CloseConversationSheet(conversation: chat.conversation) {
            try await app.close(chat.conversation)
            showClose = false
            dismiss()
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
}
