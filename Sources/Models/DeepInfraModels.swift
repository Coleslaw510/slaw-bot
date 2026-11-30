import Foundation

/// DeepInfra has no public balance endpoint. `GET /payment/usage` is the
/// authoritative spend figure, so the app shows that plus a manual starting
/// balance the user updates when they top up.
struct DeepInfraUsage: Decodable {
    let months: [DeepInfraUsageMonth]
    let initialMonth: String

    /// The month matching today when present, otherwise the newest one. The
    /// API orders months ascending, but do not rely on it.
    var current: DeepInfraUsageMonth? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM"
        formatter.timeZone = TimeZone(identifier: "UTC")
        let now = formatter.string(from: Date())
        return months.first { $0.period == now } ?? months.last
    }

    var currentCents: Int { current?.totalCost ?? 0 }
    var currentDollars: Double { Double(currentCents) / 100 }

    /// Biggest line items this month, for a short "what is spending" list.
    var topItems: [DeepInfraUsageItem] {
        (current?.items ?? []).sorted { $0.cost > $1.cost }.prefix(4).map { $0 }
    }
}

struct DeepInfraUsageMonth: Decodable, Identifiable {
    let period: String
    let items: [DeepInfraUsageItem]
    let totalCost: Int
    let invoiceId: String?

    var id: String { period }
}

struct DeepInfraUsageItem: Decodable, Identifiable {
    let units: Int
    let rate: Double
    let cost: Int
    let pricingType: String
    let model: DeepInfraModel?

    var id: String { "\(model?.modelName ?? "model")-\(pricingType)-\(cost)-\(units)" }
    var costDollars: Double { Double(cost) / 100 }
    var label: String { model?.modelName ?? "Model" }
}

struct DeepInfraModel: Decodable {
    let provider: String
    let modelName: String
    let task: String
}

/// Only the fields of `/payment/checklist` the app can show honestly.
/// `stripeBalance` is negative when funds are ready to spend.
struct DeepInfraChecklist: Decodable {
    let stripeBalance: Double?
    let recent: Double?
    let limit: Double?
    let suspended: Bool?
}
