import Foundation

extension AppStore {
    func createConversation(
        title: String,
        prompt: String,
        model: String?,
        profile: String? = nil
    ) async throws -> Conversation {
        guard let client else { throw APIError.badURL }
        noteCreate(active: true, stage: "Starting")
        defer { noteCreate(active: false, stage: "") }

        let first = try await client.createConversation(title: title, prompt: prompt, model: model)
        var task = first
        let deadline = Date().addingTimeInterval(180)

        while !task.isReady {
            if task.isFailed {
                throw APIError.server(status: 500, message: task.detail ?? "Could not start the conversation.")
            }
            if Date() > deadline {
                throw APIError.transport("The sandbox took too long to start. Try again.")
            }
            noteCreate(active: true, stage: task.progressLabel)
            try await Task.sleep(nanoseconds: 1_500_000_000)
            if let next = try await client.startTask(id: first.id) {
                task = next
            }
        }

        guard let conversationId = task.appConversationId else {
            throw APIError.server(status: 500, message: "The server did not return a conversation id.")
        }
        noteCreate(active: true, stage: "Opening")
        var conversation = try await client.conversation(id: conversationId)

        // Bind the chosen profile (model plus key and base URL) to this
        // conversation. The server keeps the choice for later turns.
        if let profile, !profile.isEmpty {
            noteCreate(active: true, stage: "Applying \(profile)")
            do {
                try await applyProfile(profile, to: conversationId, client: client)
                ConversationModelChoice.set(profile, for: conversationId)
                conversation = try await client.conversation(id: conversationId)
            } catch {
                lastError = "Started, but could not apply \(profile): \(error.localizedDescription)"
            }
        }

        await refresh(silent: true)
        return conversation
    }

    /// The sandbox can take a moment to report RUNNING after start, and the
    /// switch endpoint answers 409 until it does, so retry briefly.
    private func applyProfile(_ profile: String, to id: String, client: APIClient) async throws {
        var last: Error = APIError.server(status: 409, message: "Sandbox is not running yet.")
        for attempt in 0..<8 {
            do {
                try await client.switchProfile(conversationId: id, profile: profile)
                return
            } catch APIError.server(let status, let message) where status == 409 {
                last = APIError.server(status: status, message: message)
                if attempt < 7 { try await Task.sleep(nanoseconds: 1_500_000_000) }
            }
        }
        throw last
    }
}
