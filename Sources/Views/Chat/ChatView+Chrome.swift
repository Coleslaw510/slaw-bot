import SwiftUI
import UIKit

/// Header text, toolbar menu and the small helpers behind them. Split from
/// `ChatView` to keep both files short.
extension ChatView {
    var emptyMessage: String {
        switch chat.conversation.status {
        case .starting: return "The sandbox is starting. This usually takes a moment."
        case .paused: return "Resume the sandbox to start chatting."
        case .archived, .error: return "This sandbox is closed. Start a new conversation."
        case .running, .stopping, .unknown: return "This sandbox is warm and ready."
        }
    }

    var composerPlaceholder: String {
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
    var currentModel: String {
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

    var menu: some View {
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

    func markCurrentRead() {
        app.unread.markRead(
            chat.conversation,
            preview: app.previews.preview(for: chat.conversation.id)
        )
    }

    /// Voice answers the talker, not the sandbox. The session builds a client
    /// from the current server address each time it sends. If a send fails the
    /// transcript comes back as draft text so nothing the user said is lost.
    func configureVoice() {
        voice.makeClient = { [app] in app.voiceClient }
        voice.onReply = { [chat] prompt, reply in
            chat.appendVoiceTurn(prompt: prompt, reply: reply)
        }
    }

    /// Moves a failed voice transcript into the text box. Text chat still works
    /// when voice cannot reach the talker.
    func recoverUnsentVoice() {
        guard let text = voice.takeUnsentTranscript() else { return }
        draft = draft.isEmpty ? text : text + "\n" + draft
    }

    func rename() {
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

extension ChatView {
    /// A permission alert or a phone call interrupts the press gesture without
    /// an `onEnded`, so the finger state can be stale. When the app becomes
    /// active again, finish the turn or drop a stray one.
    func recoverHeldVoice(in phase: ScenePhase) {
        guard phase == .active, case .listening = voice.state else { return }
        if voice.holding {
            Task { await voice.finishListening() }
        } else {
            voice.pressCancelled()
        }
    }
}
