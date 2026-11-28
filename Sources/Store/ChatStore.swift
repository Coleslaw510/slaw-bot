import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published var conversation: Conversation
    @Published var timeline: [TimelineItem] = []
    @Published var pending: [MessageItem] = []
    @Published var isLive = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSending = false
    @Published var isWorking = false
    @Published var retryCount = 0
    @Published var errorMessage: String?
    @Published var failedText: String?

    weak var app: AppStore?
    let stream = EventStream()

    var events: [String: RawEvent] = [:]
    var ordered: [RawEvent] = []
    var needsReorder = false
    var lastEventTimestamp: Date?
    var runtimeFailures = 0

    var active = false
    var reconnectAttempt = 0
    var reconnectTask: Task<Void, Never>?
    var pollTask: Task<Void, Never>?
    var polling = false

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
        conversation.executionStatus = "running"
        isSending = true
        errorMessage = nil
        failedText = nil
        rebuild()

        Task {
            do {
                try await post(content, app: app)
                markSent(placeholder)
                pollSoon()
            } catch {
                pending.removeAll { $0.id == placeholder.id }
                rebuild()
                errorMessage = error.localizedDescription
                failedText = content
            }
            isSending = false
        }
    }

    private func post(_ content: String, app: AppStore) async throws {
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
        await loadHistory()
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        retryCount = 0
        runtimeFailures = 0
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
        if let app, let items = try? await app.events(conversationId: conversation.id) {
            ingestBatch(items)
        }
        isLoading = false
        connect()

        // Sandbox history is only reachable when the runtime port is open.
        // Load it after the first paint so the screen is never blocked on it.
        if timeline.isEmpty {
            Task { [weak self] in
                guard let self else { return }
                let items = await self.runtimeEvents(limit: 400)
                guard self.active, !items.isEmpty else { return }
                self.ingestBatch(items)
            }
        }
    }

    private func loadHistory() async {
        guard let app else { return }
        let items = (try? await app.events(conversationId: conversation.id)) ?? []
        ingestBatch(items)
        guard items.isEmpty else { return }
        let deep = await runtimeEvents(limit: 400)
        ingestBatch(deep)
    }
}
