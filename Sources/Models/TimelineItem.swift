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

    /// True for the local reply placeholder, which the scroll view watches so a
    /// fresh placeholder pulls the thread down.
    var isTyping: Bool {
        guard case .message(let item) = self else { return false }
        return item.isTyping
    }

    /// A message the user or the agent really wrote, not a local placeholder.
    var isRealMessage: Bool {
        guard case .message(let item) = self else { return false }
        guard !item.isTyping, !item.isPending else { return false }
        return !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
    /// A local placeholder that shows the reply is on its way. It is never
    /// saved to history.
    var isTyping: Bool = false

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
