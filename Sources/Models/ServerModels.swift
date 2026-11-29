import Foundation

struct StartTask: Decodable {
    let id: String
    let status: String?
    let detail: String?
    let appConversationId: String?
    let sandboxId: String?
    let agentServerUrl: String?

    var isReady: Bool {
        status == "READY" && appConversationId != nil
    }

    var isFailed: Bool {
        status == "ERROR"
    }

    var progressLabel: String {
        switch status {
        case "WORKING": return "Preparing sandbox"
        case "WAITING_FOR_SANDBOX": return "Waking up the sandbox"
        case "PREPARING_REPOSITORY": return "Preparing the repository"
        case "RUNNING_SETUP_SCRIPT": return "Running setup"
        case "SETTING_UP_GIT_HOOKS": return "Setting up git hooks"
        case "SETTING_UP_SKILLS": return "Loading skills"
        case "STARTING_CONVERSATION": return "Starting the conversation"
        case "READY": return "Ready"
        case "ERROR": return detail ?? "Could not start"
        default: return "Starting"
        }
    }
}

struct ServerSettingsResponse: Decodable {
    let llmApiKeySet: Bool?
    let agentSettings: AgentSettings?

    struct AgentSettings: Decodable {
        let llm: LLMSettings?
    }

    struct LLMSettings: Decodable {
        let model: String?
        let apiKey: String?
        let baseUrl: String?
    }

    var activeModel: String? {
        agentSettings?.llm?.model
    }

    var activeBaseURL: String? {
        agentSettings?.llm?.baseUrl
    }
}

struct ProfilesResponse: Decodable {
    let profiles: [LLMProfile]
    let activeProfile: String?
}

struct LLMProfile: Identifiable, Decodable, Hashable {
    let name: String
    let model: String?
    let baseUrl: String?
    let apiKeySet: Bool?

    var id: String { name }
}

struct ModelOption: Identifiable, Decodable, Hashable {
    let provider: String?
    let name: String

    var id: String {
        guard let provider, !provider.isEmpty else { return name }
        return "\(provider)/\(name)"
    }

    var displayName: String {
        name
    }
}

struct ModelPage: Decodable {
    let items: [ModelOption]
    let nextPageId: String?
}

struct ProviderOption: Decodable, Hashable {
    let name: String
    let verified: Bool?
}

struct ProviderPage: Decodable {
    let items: [ProviderOption]
    let nextPageId: String?
}

struct SecretItem: Identifiable, Decodable, Hashable {
    let name: String
    let description: String?

    var id: String { name }
}

struct SecretPage: Decodable {
    let items: [SecretItem]
    let nextPageId: String?
}

struct SuccessResponse: Decodable {
    let success: Bool?
    let message: String?
}

struct ProfileMutation: Decodable {
    let name: String
    let message: String
}
