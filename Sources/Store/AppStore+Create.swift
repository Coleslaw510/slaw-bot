import Foundation

extension AppStore {
    func createConversation(
        title: String,
        prompt: String,
        model: String?
    ) async throws -> Conversation {
        guard let client else { throw APIError.badURL }
        isCreating = true
        createStage = "Starting"
        defer {
            isCreating = false
            createStage = ""
        }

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
            createStage = task.progressLabel
            try await Task.sleep(nanoseconds: 1_500_000_000)
            if let next = try await client.startTask(id: first.id) {
                task = next
            }
        }

        guard let conversationId = task.appConversationId else {
            throw APIError.server(status: 500, message: "The server did not return a conversation id.")
        }
        createStage = "Opening"
        let conversation = try await client.conversation(id: conversationId)
        await refresh(silent: true)
        return conversation
    }
}
