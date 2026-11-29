import Foundation

enum TimelineItem: Identifiable, Equatable {
    case message(MessageItem)
    case tool(ToolItem)
    case error(ErrorItem)

    var id: String {
        switch self {
        case .message(let item): return item.id
        case .tool(let item): return item.id
        case .error(let item): return item.id
        }
    }
}

struct MessageItem: Identifiable, Equatable {
    let id: String
    let role: String
    let text: String
    let timestamp: Date?
    let isPending: Bool
    var sequence: Int = 0
    var thumbnails: [Data] = []

    var isUser: Bool { role == "user" }
}

struct ToolItem: Identifiable, Equatable {
    let id: String
    var title: String
    let toolName: String
    let kind: String
    var detail: String
    var output: String
    var exitCode: Int?
    var failed: Bool
    var isObservation: Bool
    let timestamp: Date?
}

struct ErrorItem: Identifiable, Equatable {
    let id: String
    let text: String
}
