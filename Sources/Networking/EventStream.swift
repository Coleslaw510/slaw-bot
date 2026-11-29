import Foundation

final class EventStream {
    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var pingTimer: Timer?
    private var stopped = false

    private var onEvent: (([String: Any]) -> Void)?
    private var onStateChange: ((Bool) -> Void)?

    func connect(
        url: URL,
        sessionKey: String,
        onEvent: @escaping ([String: Any]) -> Void,
        onStateChange: @escaping (Bool) -> Void
    ) {
        stop()
        stopped = false
        self.onEvent = onEvent
        self.onStateChange = onStateChange

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        var request = URLRequest(url: url)
        request.setValue(sessionKey, forHTTPHeaderField: "X-Session-API-Key")
        let task = session.webSocketTask(with: request)

        self.session = session
        self.task = task
        task.resume()
        listen()
        task.sendPing { [weak self] error in
            self?.publish(error == nil)
        }
        startPing()
    }

    func stop() {
        stopped = true
        pingTimer?.invalidate()
        pingTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        task = nil
        session = nil
    }

    private func listen() {
        guard let task, !stopped else { return }
        task.receive { [weak self] result in
            guard let self, !self.stopped else { return }
            switch result {
            case .success(let message):
                self.publish(true)
                switch message {
                case .string(let text):
                    self.handle(text)
                case .data(let data):
                    self.handle(String(decoding: data, as: UTF8.self))
                @unknown default:
                    break
                }
                self.listen()
            case .failure:
                self.publish(false)
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return
        }
        if let dictionary = object as? [String: Any] {
            dispatch(dictionary)
        } else if let array = object as? [[String: Any]] {
            array.forEach(dispatch)
        }
    }

    private func dispatch(_ dictionary: [String: Any]) {
        var event = dictionary
        if dictionary["kind"] == nil {
            if let nested = dictionary["event"] as? [String: Any] {
                event = nested
            } else if let nested = dictionary["payload"] as? [String: Any] {
                event = nested
            }
        }
        guard event["kind"] != nil || event["llm_message"] != nil else { return }
        onEvent?(event)
    }

    private func startPing() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.pingTimer?.invalidate()
            self.pingTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                self?.task?.sendPing { error in
                    self?.publish(error == nil)
                }
            }
        }
    }

    private func publish(_ connected: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.onStateChange?(connected)
        }
    }
}
