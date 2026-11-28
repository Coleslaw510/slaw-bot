import Foundation

extension ChatStore {
    func connect() {
        guard active else { return }
        guard conversation.status.canChat else {
            isLive = false
            return
        }
        guard let app,
              let key = conversation.sessionApiKey, !key.isEmpty,
              let base = RuntimeURL.resolve(
                conversation: conversation,
                serverBase: app.baseURL,
                override: app.runtimeOverride
              ),
              let socket = RuntimeURL.websocket(
                base: base,
                conversationId: conversation.id,
                sessionKey: key
              ) else {
            isLive = false
            scheduleReconnect()
            return
        }

        stream.connect(url: socket, sessionKey: key) { [weak self] json in
            Task { @MainActor in self?.ingest(json) }
        } onStateChange: { [weak self] connected in
            Task { @MainActor in self?.handleState(connected) }
        }
    }

    func handleState(_ connected: Bool) {
        isLive = connected
        if connected {
            reconnectAttempt = 0
            retryCount = 0
            errorMessage = nil
            pollTask?.cancel()
            pollTask = nil
        } else if active {
            scheduleReconnect()
        }
    }

    func scheduleReconnect() {
        // Stop automatic retries once the runtime is clearly unreachable;
        // the "Retry" banner action calls reload() and resets the counter.
        guard active, reconnectTask == nil, reconnectAttempt < 6 else { return }
        reconnectAttempt += 1
        retryCount = reconnectAttempt
        let delay = min(12.0, 1.2 * Double(reconnectAttempt))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self else { return }
            self.reconnectTask = nil
            guard self.active else { return }
            if self.reconnectAttempt >= 3 { self.startFallbackPolling() }
            self.connect()
        }
    }

    func startFallbackPolling() {
        guard pollTask == nil, let app else { return }
        pollTask = Task { [weak self] in
            var emptyResults = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self, self.active else { return }
                guard let items = try? await app.events(conversationId: self.conversation.id) else { continue }
                items.forEach(self.ingest)
                emptyResults = items.isEmpty ? emptyResults + 1 : 0
                if emptyResults >= 3 {
                    self.pollTask = nil
                    return
                }
            }
        }
    }
}
