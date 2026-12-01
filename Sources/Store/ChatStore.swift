import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published var conversation: Conversation
    @Published var timeline: [TimelineItem] = []
    @Published var pending: [MessageItem] = []
    /// Voice turns answered by the talker. The sandbox never sees these, so
    /// they live beside the transcript and are shown after it.
    @Published var voiceMessages: [MessageItem] = []
    @Published var isLive = false
    @Published private(set) var isLoading = true
    static let endedStates: Set<String> = [
        "finished", "idle", "error", "stuck", "paused", "stopped", "deleting", "cancelled"
    ]

    @Published private(set) var isSending = false

    /// `private(set)` is file-private, so the send flow in another file
    /// updates this through here.
    func noteSending(_ sending: Bool) {
        isSending = sending
    }
    @Published var isWorking = false
    @Published var activity: AgentActivity = .idle
    @Published var lastSignal = Date.distantPast
    @Published var retryCount = 0
    @Published var errorMessage: String?
    @Published var failedText: String?
    @Published var failedAttachments: [PendingAttachment] = []
    var thumbs: [String: [Data]] = [:]

    weak var app: AppStore?
    let stream = EventStream()

    var events: [String: RawEvent] = [:]
    var ordered: [RawEvent] = []
    var needsReorder = false
    var lastEventTimestamp: Date?
    var statusAt = Date.distantPast
    var nextSequence = 1
    /// Offset between this device's clock and the server's, learned from the
    /// newest event timestamp. A just-sent message is stamped in server time so
    /// it keeps its place above the reply even when the phone clock drifts.
    var serverOffset: TimeInterval = 0
    var newestServerTime = Date.distantPast

    func noteServerTime(_ date: Date) {
        guard date > newestServerTime else { return }
        newestServerTime = date
        // Only trust a timestamp that is close to now. Loading day-old history
        // must not shift every new message by a day.
        guard abs(date.timeIntervalSinceNow) < 120 else { return }
        serverOffset = date.timeIntervalSinceNow
    }

    func serverNow() -> Date {
        Date().addingTimeInterval(serverOffset)
    }

    func takeSequence() -> Int {
        let value = nextSequence
        nextSequence += 1
        return value
    }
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
        var next = updated
        let server = (next.executionStatus ?? "").lowercased()
        if Self.endedStates.contains(server) {
            statusAt = Date()
            next.executionStatus = server
        }
        conversation = next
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
        if let app, let items = try? await app.events(conversationId: conversation.id, recent: true) {
            ingestBatch(items)
        }
        isLoading = false
        connect()

        // Sandbox history is only reachable when the runtime port is open.
        // Load it after the first paint so the screen is never blocked on it.
        if timeline.isEmpty {
            Task { [weak self] in
                guard let self else { return }
                let items = await self.runtimeEvents(limit: 100)
                guard self.active, !items.isEmpty else { return }
                self.ingestBatch(items)
            }
        }
    }

    private func loadHistory() async {
        guard let app else { return }
        let items = (try? await app.events(conversationId: conversation.id, recent: true)) ?? []
        ingestBatch(items)
        guard items.isEmpty else { return }
        let deep = await runtimeEvents(limit: 100)
        ingestBatch(deep)
    }
}
