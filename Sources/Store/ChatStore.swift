import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var conversation: Conversation
    @Published private(set) var timeline: [TimelineItem] = []
    @Published private(set) var pending: [MessageItem] = []
    @Published var isLive = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSending = false
    @Published private(set) var isWorking = false
    @Published var retryCount = 0
    @Published var errorMessage: String?
    @Published var failedText: String?

    weak var app: AppStore?
    let stream = EventStream()
    private var events: [String: RawEvent] = [:]
    var active = false
    var reconnectAttempt = 0
    var reconnectTask: Task<Void, Never>?
    var pollTask: Task<Void, Never>?

    init(conversation: Conversation) {
        self.conversation = conversation
    }

    func start(app: AppStore) {
        guard !active else { return }
        active = true
        self.app = app
        Task { await bootstrap() }
    }

    func stop() {
        active = false
        isLive = false
        stream.stop()
        reconnectTask?.cancel()
        reconnectTask = nil
        pollTask?.cancel()
        pollTask = nil
    }

    func updateConversation(_ updated: Conversation) {
        guard updated != conversation else { return }
        let wasRunning = conversation.status.canChat
        conversation = updated
        rebuild()
        guard updated.status.canChat != wasRunning else { return }
        if updated.status.canChat {
            connect()
        } else {
            stream.stop()
            reconnectTask?.cancel()
            reconnectTask = nil
            pollTask?.cancel()
            pollTask = nil
            isLive = false
        }
    }

    func send(_ text: String) {
        let content = text.trimmed
        guard !content.isEmpty, let app else { return }
        let placeholder = MessageItem(
            id: "pending-\(UUID().uuidString)",
            role: "user",
            text: content,
            timestamp: Date(),
            isPending: true
        )
        pending.append(placeholder)
        rebuild()
        isSending = true
        errorMessage = nil
        failedText = nil

        Task {
            do {
                do {
                    try await app.sendMessage(conversationId: conversation.id, text: content)
                } catch {
                    guard let key = conversation.sessionApiKey,
                          let base = RuntimeURL.resolve(
                            conversation: conversation,
                            serverBase: app.baseURL,
                            override: app.runtimeOverride
                          ) else { throw error }
                    try await RuntimeClient.send(
                        base: base,
                        conversationId: conversation.id,
                        sessionKey: key,
                        text: content
                    )
                }
                markSent(placeholder)
            } catch {
                pending.removeAll { $0.id == placeholder.id }
                rebuild()
                errorMessage = error.localizedDescription
                failedText = content
            }
            isSending = false
        }
    }

    func resume() async {
        guard let app else { return }
        do {
            try await app.resume(conversation)
            conversation.sandboxStatus = "RUNNING"
            if let updated = try? await app.latestConversation(id: conversation.id),
               updated.status == .running {
                conversation = updated
            }
            connect()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pause() async {
        guard let app else { return }
        do {
            try await app.pause(conversation)
            stream.stop()
            reconnectTask?.cancel()
            reconnectTask = nil
            pollTask?.cancel()
            pollTask = nil
            isLive = false
            conversation.sandboxStatus = "PAUSED"
            if let updated = try? await app.latestConversation(id: conversation.id),
               updated.status == .paused {
                conversation = updated
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reload() async {
        guard let app else { return }
        if let updated = try? await app.latestConversation(id: conversation.id) {
            conversation = updated
        }
        if let items = try? await app.events(conversationId: conversation.id) {
            items.forEach(ingest)
        }
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        retryCount = 0
        stream.stop()
        isLive = false
        connect()
    }

    private func bootstrap() async {
        isLoading = true
        if let app, let updated = try? await app.latestConversation(id: conversation.id) {
            conversation = updated
        }
        guard active else { return }
        isLoading = false
        if let app, let items = try? await app.events(conversationId: conversation.id) {
            items.forEach(ingest)
        }
        connect()
    }

    func ingest(_ json: [String: Any]) {
        guard let event = RawEvent(json: json) else { return }
        var statusChanged = false
        if let status = event.executionStatus, status != conversation.executionStatus {
            conversation.executionStatus = status
            statusChanged = true
        }
        guard !event.isHidden else {
            if statusChanged { rebuild() }
            return
        }
        events[event.id] = event

        if event.isMessage, event.role == "user" {
            removePending(matching: event.text)
        }

        if event.source == "user" || event.isAction {
            conversation.executionStatus = "running"
        } else if event.isMessage, event.role == "assistant" {
            conversation.executionStatus = "finished"
        }

        rebuild()
    }

    private func markSent(_ placeholder: MessageItem) {
        guard let index = pending.firstIndex(where: { $0.id == placeholder.id }) else { return }
        conversation.executionStatus = "running"
        pending[index] = MessageItem(
            id: placeholder.id,
            role: placeholder.role,
            text: placeholder.text,
            timestamp: placeholder.timestamp,
            isPending: false
        )
        rebuild()
    }

    private func removePending(matching text: String?) {
        guard let text = text?.trimmed, !text.isEmpty else { return }
        if let index = pending.firstIndex(where: { $0.text.trimmed == text }) {
            pending.remove(at: index)
        }
    }

    private func rebuild() {
        let output = ChatTimelineBuilder.build(
            events: Array(events.values),
            pending: pending,
            canChat: conversation.status.canChat,
            isExecuting: conversation.isExecuting
        )
        timeline = output.items
        isWorking = output.isWorking
    }
}
