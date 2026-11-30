import Foundation
import Combine

@MainActor
final class AppStore: ObservableObject {
    static let defaultServerURL = "http://localhost:3000"
    private static let serverKey = "slawbot.serverURL"
    private static let runtimeKey = "slawbot.runtimeOverride"
    private static let tokenKey = "slawbot.accessToken"
    private static let appearanceKey = "slawbot.appearance"

    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: Self.serverKey) }
    }
    @Published var accessToken: String {
        didSet { KeychainStore.set(accessToken, for: Self.tokenKey) }
    }
    @Published var runtimeOverride: String {
        didSet { UserDefaults.standard.set(runtimeOverride, forKey: Self.runtimeKey) }
    }
    @Published var appearance: AppearanceMode {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey) }
    }

    @Published var conversations: [Conversation] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isRefreshing = false
    @Published var isReachable = false
    @Published var lastError: String?
    @Published var settings: ServerSettingsResponse?
    @Published var memoryContent = ""
    @Published var profiles: [LLMProfile] = []
    @Published var activeProfile: String?
    @Published var secrets: [SecretItem] = []
    @Published private(set) var isCreating = false
    @Published private(set) var createStage = ""

    /// `private(set)` is file-private, so the create flow in another file
    /// updates progress through this.
    func noteCreate(active: Bool, stage: String) {
        isCreating = active
        createStage = stage
    }

    let notify = NotifyStore()
    let previews = PreviewStore()
    let unread = UnreadStore()
    let activity = ActivityStore()
    let runtime = RuntimeReachability()
    @Published var olderPageId: String?
    var listEpoch = 0

    private var pollTask: Task<Void, Never>?
    private var started = false
    private var refreshInFlight = false
    var backfillAllowed = true
    var lastBackfill = Date.distantPast
    /// Set by ChatView so a poll does not flag the chat the user is reading.
    var openChatId: String?

    init() {
        let defaults = UserDefaults.standard
        serverURL = defaults.string(forKey: Self.serverKey) ?? Self.defaultServerURL
        runtimeOverride = defaults.string(forKey: Self.runtimeKey) ?? ""
        accessToken = KeychainStore.read(Self.tokenKey) ?? ""
        appearance = AppearanceMode(rawValue: defaults.string(forKey: Self.appearanceKey) ?? "") ?? .system
    }

    var client: APIClient? {
        APIClient(baseURLString: serverURL, token: accessToken)
    }

    var baseURL: URL? { client?.baseURL }

    var activeModel: String {
        settings?.activeModel ?? profiles.first(where: { $0.name == activeProfile })?.model ?? "default model"
    }

    func start() {
        guard !started else { return }
        started = true
        Task {
            await refresh()
            await loadSettings()
            startPolling()
        }
    }

    func refresh(silent: Bool = false) async {
        guard !refreshInFlight else { return }
        guard let client else {
            if !silent { lastError = "Set a valid server address in Settings." }
            return
        }
        refreshInFlight = true
        if silent { isRefreshing = true } else if conversations.isEmpty { isLoading = true }
        defer {
            isLoading = false
            isRefreshing = false
            refreshInFlight = false
        }
        do {
            if !silent { listEpoch += 1 }
            let epoch = listEpoch
            let page = try await client.searchConversations(limit: 100)
            guard silent || epoch == listEpoch else { return }
            publish(merge(page.items, replacing: false))
            isReachable = true
            lastError = nil
            if !silent {
                olderPageId = nil
                if let next = page.nextPageId {
                    let first = page.items
                    Task { await self.loadRest(first: first, after: next, epoch: epoch) }
                } else {
                    publish(page.items, announceNew: false)
                }
            }
        } catch {
            isReachable = false
            if !silent { lastError = error.localizedDescription }
        }
        if isReachable {
            scheduleBackfill()
        }
    }

    func close(_ conversation: Conversation) async throws {
        guard let client else { throw APIError.badURL }
        try await client.deleteConversation(id: conversation.id)
        conversations.removeAll { $0.id == conversation.id }
        previews.forget(conversation.id)
        unread.forget(conversation.id)
        activity.forget(conversation.id)
    }

    func pause(_ conversation: Conversation) async throws {
        guard let client, let sandbox = conversation.sandboxId else { return }
        try await client.pauseSandbox(id: sandbox)
        await refresh(silent: true)
    }

    func resume(_ conversation: Conversation) async throws {
        guard let client, let sandbox = conversation.sandboxId else { return }
        try await client.resumeSandbox(id: sandbox)
        await refresh(silent: true)
    }

    func rename(_ conversation: Conversation, to title: String) async throws {
        guard let client else { throw APIError.badURL }
        let updated = try await client.renameConversation(id: conversation.id, title: title)
        if let index = conversations.firstIndex(where: { $0.id == updated.id }) {
            conversations[index] = updated
        }
    }

    func latestConversation(id: String) async throws -> Conversation {
        guard let client else { throw APIError.badURL }
        return try await client.conversation(id: id)
    }

    func sendMessage(conversationId: String, text: String) async throws {
        guard let client else { throw APIError.badURL }
        try await client.sendMessage(conversationId: conversationId, text: text)
    }

    func sendMessage(conversationId: String, blocks: [[String: Any]]) async throws {
        guard let client else { throw APIError.badURL }
        try await client.sendMessage(conversationId: conversationId, blocks: blocks)
    }

    func loadOlder() async {
        guard !refreshInFlight, let client, let pageId = olderPageId else { return }
        refreshInFlight = true
        defer { refreshInFlight = false }
        let epoch = listEpoch
        guard let page = try? await client.searchConversations(limit: 100, pageId: pageId) else { return }
        guard epoch == listEpoch else { return }
        olderPageId = page.nextPageId
        publish(merge(page.items, replacing: false), announceNew: false)
    }

    func events(
        conversationId: String,
        since: Date? = nil,
        recent: Bool = false
    ) async throws -> [[String: Any]] {
        guard let client else { throw APIError.badURL }
        return try await client.events(
            conversationId: conversationId,
            limit: recent ? 80 : 100,
            since: since,
            recent: recent
        )
    }

    func loadSettings() async {
        guard let client else { return }
        do {
            async let settingsTask = client.loadSettings()
            async let profilesTask = client.profiles()
            settings = try await settingsTask
            let profileResponse = try await profilesTask
            profiles = profileResponse.profiles
            activeProfile = profileResponse.activeProfile
                ?? settings?.activeModel.flatMap { model in
                    profileResponse.profiles.first(where: { $0.model == model })?.name
                }
            isReachable = true
            lastError = nil
        } catch {
            if lastError == nil { lastError = error.localizedDescription }
        }
    }

    func saveLLM(model: String, apiKey: String, baseURL: String) async throws {
        guard let client else { throw APIError.badURL }
        try await client.updateLLM(model: model, apiKey: apiKey, baseURL: baseURL)
        await loadSettings()
    }

    func activateProfile(_ name: String) async throws {
        guard let client else { throw APIError.badURL }
        try await client.activateProfile(name: name)
        await loadSettings()
    }

    func models(query: String, verifiedOnly: Bool) async throws -> [ModelOption] {
        guard let client else { throw APIError.badURL }
        let page = try await client.models(query: query, verifiedOnly: verifiedOnly)
        return page.items
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard let self else { return }
                await self.refresh(silent: true)
                if self.settings == nil { await self.loadSettings() }
            }
        }
    }
}
