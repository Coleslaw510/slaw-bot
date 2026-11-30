import Foundation
import Combine

/// Tracks DeepInfra spend and an optional manual balance. DeepInfra publishes
/// no balance endpoint, so the balance is `startingBalance - spend this month`
/// unless `/payment/checklist` answers with a real figure for the key.
@MainActor
final class DeepInfraStore: ObservableObject {
    private static let keychainKey = "slawbot.deepinfraKey"
    private static let startingBalanceKey = "slawbot.deepinfraStartingBalance"

    @Published var apiKey: String {
        didSet { KeychainStore.set(apiKey, for: Self.keychainKey) }
    }
    /// Dollars the user had before this month's usage. Edited by hand.
    @Published var startingBalanceText: String {
        didSet { UserDefaults.standard.set(startingBalanceText, forKey: Self.startingBalanceKey) }
    }
    @Published private(set) var usage: DeepInfraUsage?
    @Published private(set) var checklist: DeepInfraChecklist?
    @Published private(set) var isLoading = false
    @Published var error: String?
    @Published private(set) var lastUpdated: Date?

    init() {
        apiKey = KeychainStore.read(Self.keychainKey) ?? ""
        startingBalanceText = UserDefaults.standard.string(forKey: Self.startingBalanceKey) ?? ""
    }

    var hasKey: Bool { !apiKey.trimmed.isEmpty }

    var startingBalance: Double? {
        Double(startingBalanceText.replacingOccurrences(of: "$", with: "").trimmed)
    }

    var spentThisMonth: Double? { usage?.currentDollars }

    /// Real funds from the API when available, otherwise the manual estimate.
    var balance: Double? {
        if let stripe = checklist?.stripeBalance, stripe != 0 {
            return -stripe
        }
        guard let starting = startingBalance, let spent = spentThisMonth else { return nil }
        return starting - spent
    }

    var isEstimated: Bool { checklist?.stripeBalance == nil || checklist?.stripeBalance == 0 }

    var headline: String? {
        if let balance { return Self.money(balance) }
        if let spent = spentThisMonth { return "\(Self.money(spent)) used" }
        return nil
    }

    func refresh() async {
        let key = apiKey.trimmed
        guard !key.isEmpty else {
            error = "Add your DeepInfra API key first."
            usage = nil
            return
        }
        isLoading = true
        error = nil
        defer { isLoading = false }
        let client = DeepInfraClient(apiKey: key)
        do {
            usage = try await client.usage()
            lastUpdated = Date()
        } catch {
            self.error = error.localizedDescription
            return
        }
        // The checklist is a bonus: it needs the billing:read scope, so a
        // failure here must not hide the usage figure that did load.
        checklist = try? await client.checklist()
    }

    func refreshIfNeeded() async {
        guard hasKey, usage == nil, !isLoading else { return }
        await refresh()
    }

    func saveKey(_ value: String) async {
        apiKey = value.trimmed
        usage = nil
        checklist = nil
        await refresh()
    }

    func saveStartingBalance(_ value: String) {
        startingBalanceText = value.trimmed
    }

    func signOut() {
        apiKey = ""
        usage = nil
        checklist = nil
        lastUpdated = nil
        error = nil
    }

    static func money(_ value: Double) -> String {
        String(format: "$%.2f", value)
    }
}
