import Foundation

extension ChatStore {
    func connect() {
        guard active else { return }
        guard conversation.status.canChat else {
            isLive = false
            return
        }
        guard let app, app.runtime.allowsRequest(),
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
            startFallbackPolling()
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
            // The socket can be blocked while the runtime port is not
            // reachable. Polling keeps replies flowing either way.
            startFallbackPolling()
            scheduleReconnect()
        }
    }

    func scheduleReconnect() {
        guard active, reconnectTask == nil, reconnectAttempt < 8 else { return }
        reconnectAttempt += 1
        if reconnectAttempt >= 3 { retryCount = reconnectAttempt }
        let delay = min(12.0, 2.5 * Double(reconnectAttempt))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self else { return }
            self.reconnectTask = nil
            guard self.active else { return }
            self.connect()
        }
    }

    func startFallbackPolling() {
        guard active, pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.active else { return }
                await self.pollOnce()
                let busy = self.isWorking || self.isSending
                let runtimeUp = self.app?.runtime.allowsRequest() ?? false
                let interval: UInt64 = !runtimeUp ? 4_000_000_000 : (busy ? 1_200_000_000 : 3_000_000_000)
                try? await Task.sleep(nanoseconds: interval)
            }
        }
    }

    /// Fetches once right away, so a reply after a send shows up quickly.
    func pollSoon() {
        startFallbackPolling()
        Task { await pollOnce() }
    }

    func pollOnce() async {
        guard active, let app, !polling else { return }
        polling = true
        defer { polling = false }

        let since = lastEventTimestamp
        var items: [[String: Any]] = []
        if let fetched = try? await app.events(conversationId: conversation.id, since: since) {
            items = fetched
        } else if let fetched = try? await app.events(conversationId: conversation.id) {
            items = fetched
        }
        if items.isEmpty {
            items = await runtimeEvents(limit: 80)
        }
        ingestBatch(items)
    }
}
