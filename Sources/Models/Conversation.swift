import Foundation

struct Conversation: Identifiable, Codable, Hashable {
    let id: String
    var title: String?
    var sandboxId: String?
    var llmModel: String?
    var createdAt: Date?
    var updatedAt: Date?
    var sandboxStatus: String?
    var executionStatus: String?
    var conversationUrl: String?
    var sessionApiKey: String?

    var displayTitle: String {
        let candidate = title?.trimmed ?? ""
        return candidate.isEmpty ? "Conversation \(id.prefix(5))" : candidate
    }

    var displayModel: String {
        guard let model = llmModel, !model.isEmpty else { return "default model" }
        return model.split(separator: "/").last.map(String.init) ?? model
    }

    var status: RuntimeStatus {
        RuntimeStatus(sandbox: sandboxStatus, execution: executionStatus)
    }

    var updatedDate: Date {
        updatedAt ?? createdAt ?? .distantPast
    }

    var isExecuting: Bool {
        executionStatus == "running" || executionStatus == "waiting_for_confirmation"
    }

    var runtimeURL: URL? {
        guard let raw = conversationUrl else { return nil }
        return URL(string: raw)
    }
}

enum RuntimeStatus: Equatable {
    case running
    case paused
    case starting
    case stopping
    case error
    case archived
    case unknown

    init(sandbox: String?, execution: String?) {
        let value = (sandbox ?? "").uppercased()
        switch value {
        case "RUNNING":
            self = .running
        case "PAUSED":
            self = .paused
        case "STARTING", "WAITING_FOR_SANDBOX", "PREPARING_REPOSITORY",
             "RUNNING_SETUP_SCRIPT", "SETTING_UP_GIT_HOOKS", "SETTING_UP_SKILLS",
             "STARTING_CONVERSATION":
            self = .starting
        case "STOPPING":
            self = .stopping
        case "ERROR":
            self = .error
        case "MISSING", "":
            self = .archived
        default:
            self = execution == nil ? .unknown : .running
        }
    }

    var label: String {
        switch self {
        case .running: return "Running"
        case .paused: return "Paused"
        case .starting: return "Starting"
        case .stopping: return "Stopping"
        case .error: return "Error"
        case .archived: return "Archived"
        case .unknown: return "Unknown"
        }
    }

    var isActive: Bool {
        switch self {
        case .running, .paused, .starting: return true
        default: return false
        }
    }

    var canChat: Bool {
        self == .running
    }
}
