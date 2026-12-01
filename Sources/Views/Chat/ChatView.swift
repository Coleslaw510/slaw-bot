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
                callButton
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
        .task { @MainActor in
            app.openChatId = chat.conversation.id
            markCurrentRead()
            chat.start(app: app)
            configureVoice()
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
            voice.cancel()
            releaseCall()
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
        .onChange(of: voice.unsentTranscript) { _, value in
            guard value != nil else { return }
            recoverUnsentVoice()
        }
        .onChange(of: call?.unsentTranscript) { _, value in
            guard value != nil else { return }
            recoverUnsentCall()
        }
        .onChange(of: showCall) { _, shown in
            // Leaving call mode hands any unsent words back to the composer.
            if !shown { recoverUnsentCall() }
        }
        .onChange(of: scenePhase) { _, phase in
            // A call cannot survive the app leaving the foreground, or the
            // system call UI would stay up with no one behind it.
            if phase == .background, call?.state.isActive == true {
                // End and close together, so the call screen cannot linger.
                endCall()
                showCall = false
            }
            // A system permission alert or a call interrupts the touch gesture
            // without an `onEnded`, so the finger state can be stale. When the
            // permission prompt returns, finish the turn (or drop a stray one).
            guard phase == .active, case .listening = voice.state else { return }
            if voice.holding {
                Task { await voice.finishListening() }
            } else {
                voice.pressCancelled()
            }
        }
        .fullScreenCover(isPresented: $showCall) {
            if let call {
                CallView(session: call, onClose: closeCall) {
                    openSettings()
                }
            }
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
}
