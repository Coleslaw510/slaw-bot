import Foundation

struct DeepSeekBalance: Decodable {
    let isAvailable: Bool
    let balanceInfos: [DeepSeekBalanceInfo]

    var primary: DeepSeekBalanceInfo? { balanceInfos.first }
}

struct DeepSeekBalanceInfo: Decodable, Identifiable {
    let currency: String
    let totalBalance: String
    let grantedBalance: String
    let toppedUpBalance: String

    var id: String { currency }

    var symbol: String {
        switch currency.uppercased() {
        case "CNY": return "¥"
        case "USD": return "$"
        default: return ""
        }
    }

    var displayTotal: String { symbol + totalBalance }
}
