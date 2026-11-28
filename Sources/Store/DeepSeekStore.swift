import Foundation
import Combine

@MainActor
final class DeepSeekStore: ObservableObject {
    private static let keychainKey = "slawbot.deepseekKey"

    @Published var apiKey: String {
        didSet { KeychainStore.set(apiKey, for: Self.keychainKey) }
    }
    @Published private(set) var balance: DeepSeekBalance?
    @Published private(set) var isLoading = false
    @Published var error: String?
    @Published private(set) var lastUpdated: Date?

    init() {
        apiKey = KeychainStore.read(Self.keychainKey) ?? ""
    }

    var hasKey: Bool { !apiKey.trimmed.isEmpty }

    var headline: String? {
        guard let balance, let primary = balance.primary else { return nil }
        return primary.displayTotal
    }

    func refresh() async {
        let key = apiKey.trimmed
        guard !key.isEmpty else {
            error = "Add your DeepSeek API key first."
            balance = nil
            return
        }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            balance = try await DeepSeekClient(apiKey: key).fetchBalance()
            lastUpdated = Date()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refreshIfNeeded() async {
        guard hasKey, balance == nil, !isLoading else { return }
        await refresh()
    }

    func saveKey(_ value: String) async {
        apiKey = value.trimmed
        balance = nil
        await refresh()
    }

    func signOut() {
        apiKey = ""
        balance = nil
        lastUpdated = nil
        error = nil
    }
}
