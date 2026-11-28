import Foundation

/// Watches conversation state and publishes an ntfy message when a task stops
/// running. Polling happens through `AppStore.refresh`, so a notification is
/// only sent while the app is running; `tools/ntfy_watch.py` covers the case
/// where the phone is locked.
@MainActor
final class NotifyStore: ObservableObject {
    private static let settingsKey = "slawbot.notify"
    private static let tokenKey = "slawbot.notifyToken"

    @Published var settings: NotifySettings {
        didSet { persist() }
    }
    @Published var token: String {
        didSet { KeychainStore.set(token, for: Self.tokenKey) }
    }
    @Published private(set) var isSendingTest = false

    private var running: [String: Bool] = [:]
    private var errored: [String: Bool] = [:]
    private var startedAt: [String: Date] = [:]
    private var baseURL: String?

    init() {
        settings = Self.load()
        token = KeychainStore.read(Self.tokenKey) ?? ""
    }

    var isReady: Bool { settings.enabled && settings.topicIsValid }

    /// Called after every conversation refresh. The first sighting of a
    /// conversation only records its state, so opening the app never replays
    /// notifications for history.
    func track(_ conversations: [Conversation], serverURL: String) {
        if baseURL != serverURL {
            baseURL = serverURL
            running = [:]
            errored = [:]
            startedAt = [:]
        }
        // State is tracked even while notifications are off, so turning the
        // switch on mid-task still reports that task's result.
        for conversation in conversations { evaluate(conversation) }
    }

    private func evaluate(_ conversation: Conversation) {
        let id = conversation.id
        let isRunning = conversation.isExecuting
        let hasError = (conversation.sandboxStatus ?? "").uppercased() == "ERROR"
        let wasRunning = running[id]
        let hadError = errored[id] ?? false

        running[id] = isRunning
        errored[id] = hasError

        if isRunning {
            if startedAt[id] == nil { startedAt[id] = Date() }
            return
        }

        let started = startedAt[id]
        startedAt[id] = nil
        guard wasRunning != nil else { return }

        let failed = hasError && !hadError
        let finished = (wasRunning == true) && !hasError
        guard isReady else { return }
        if failed {
            guard settings.notifyFailed else { return }
        } else if finished {
            guard settings.notifyFinished else { return }
        } else {
            return
        }

        var lines: [String] = []
        if settings.showTitle { lines.append(conversation.displayTitle) }
        if let started { lines.append("Took \(Self.duration(from: started, to: Date()))") }
        if failed { lines.append("Open the app for the error.") }
        if lines.isEmpty { lines.append(failed ? "A task failed." : "A task finished.") }

        let message = NtfyMessage(
            title: failed ? "Task failed" : "Task finished",
            body: lines.joined(separator: "\n"),
            priority: failed ? 5 : 3,
            tags: failed ? ["rotating_light"] : ["white_check_mark"]
        )
        publish(message)
    }

    func publish(_ message: NtfyMessage) {
        guard settings.topicIsValid else { return }
        let resolved = settings.resolved
        let client = NtfyClient(server: resolved.server, topic: resolved.topic, token: token)
        Task { try? await client.send(message) }
    }

    func sendTest() async -> String {
        guard settings.topicIsValid else {
            return "Add a topic first, or tap Generate."
        }
        isSendingTest = true
        defer { isSendingTest = false }
        let resolved = settings.resolved
        let client = NtfyClient(server: resolved.server, topic: resolved.topic, token: token)
        let now = Date().formatted(date: .omitted, time: .shortened)
        do {
            try await client.send(NtfyMessage(
                title: "Slaw Bot test",
                body: "Notifications are connected. \(now)",
                priority: 3,
                tags: ["bell"]
            ))
            return "Test sent to \(resolved.topic)."
        } catch {
            return error.localizedDescription
        }
    }

    static func duration(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m \(seconds % 60)s" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.settingsKey)
    }

    private static func load() -> NotifySettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let decoded = try? JSONDecoder().decode(NotifySettings.self, from: data) else {
            return NotifySettings()
        }
        return decoded
    }
}
