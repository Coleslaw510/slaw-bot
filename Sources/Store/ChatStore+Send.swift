import Foundation

extension ChatStore {
    func send(_ text: String, attachments: [PendingAttachment] = []) {
        let content = text.trimmed
        let files = Array(attachments.prefix(6))
        guard !content.isEmpty || !files.isEmpty, let app else { return }
        let display = content.isEmpty ? "Please look at the attached files." : content
        rememberThumbs(display, files: files)

        let placeholder = MessageItem(
            id: "pending-\(UUID().uuidString)",
            role: "user",
            text: display,
            timestamp: serverNow(),
            isPending: true,
            sequence: takeSequence()
        )
        let previousStatus = conversation.executionStatus
        pending.append(placeholder)
        conversation.executionStatus = "running"
        noteSending(true)
        errorMessage = nil
        failedText = nil
        failedAttachments = []
        noteSignal()
        rebuild()

        Task {
            do {
                try await deliver(content, attachments: files, app: app)
                markSent(placeholder)
                pollSoon()
            } catch {
                pending.removeAll { $0.id == placeholder.id }
                // Put the old status back, so a failed send cannot leave the
                // thread looking like the agent is still working.
                conversation.executionStatus = previousStatus
                rebuild()
                errorMessage = error.localizedDescription
                failedText = content.isEmpty ? nil : content
                failedAttachments = files
            }
            noteSending(false)
        }
    }

    private func rememberThumbs(_ key: String, files: [PendingAttachment]) {
        let images = files.filter(\.isImage).prefix(3).map(\.data)
        guard !images.isEmpty else { return }
        thumbs[key] = Array(images)
        if thumbs.count > 12, let oldest = thumbs.keys.first {
            thumbs.removeValue(forKey: oldest)
        }
    }

    private func deliver(
        _ content: String,
        attachments: [PendingAttachment],
        app: AppStore
    ) async throws {
        let uploaded = try await upload(attachments, app: app)
        let blocks = MessagePayload.blocks(
            text: content,
            attachments: attachments,
            remotePaths: uploaded.paths,
            sandboxMisses: uploaded.misses
        )
        do {
            try await app.sendMessage(conversationId: conversation.id, blocks: blocks)
        } catch {
            guard let key = conversation.sessionApiKey,
                  let base = RuntimeURL.resolve(
                    conversation: conversation,
                    serverBase: app.baseURL,
                    override: app.runtimeOverride
                  ) else { throw error }
            try await RuntimeClient.send(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                blocks: blocks
            )
        }
    }

    private func upload(
        _ attachments: [PendingAttachment],
        app: AppStore
    ) async throws -> (paths: [String], misses: [String]) {
        guard !attachments.isEmpty else { return ([], []) }
        let base = RuntimeURL.resolve(
            conversation: conversation,
            serverBase: app.baseURL,
            override: app.runtimeOverride
        )
        let key = conversation.sessionApiKey
        var paths: [String] = []
        var misses: [String] = []

        for attachment in attachments {
            let path = MessagePayload.sandboxPath(for: attachment)
            guard let base, let key, !key.isEmpty else {
                if attachment.isImage {
                    misses.append(attachment.name)
                    continue
                }
                throw APIError.transport(
                    "Files need a reachable sandbox runtime. Set Runtime host in Settings, or send a photo instead."
                )
            }
            do {
                try await RuntimeClient.upload(
                    base: base,
                    sessionKey: key,
                    absolutePath: path,
                    filename: attachment.name,
                    mime: attachment.mime,
                    data: attachment.data
                )
                app.runtime.succeeded()
                paths.append(path)
            } catch {
                app.runtime.failed()
                if attachment.isImage {
                    misses.append(attachment.name)
                    continue
                }
                throw APIError.transport(
                    "Couldn't copy \(attachment.name) into the sandbox. "
                        + "The runtime port has to be reachable from the phone. "
                        + "Set Runtime host in Settings. \(error.localizedDescription)"
                )
            }
        }
        return (paths, misses)
    }
}
