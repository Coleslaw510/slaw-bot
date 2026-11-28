import Foundation

/// ntfy configuration. A topic is the shared secret: anyone who knows the
/// topic name on that server can read and publish to it, so the app generates
/// long random ones.
struct NotifySettings: Codable, Equatable {
    var enabled = false
    var server = NotifySettings.defaultServer
    var topic = ""
    var notifyFinished = true
    var notifyFailed = true
    var showTitle = true

    static let defaultServer = "https://ntfy.sh"

    var resolved: (server: String, topic: String) { Self.split(server: server, topic: topic) }
    var topicIsValid: Bool { Self.isValidTopic(resolved.topic) }

    /// ntfy accepts 1-64 characters from A-Z, a-z, 0-9, "-" and "_".
    static func isValidTopic(_ raw: String) -> Bool {
        let value = raw.trimmed
        guard (1...64).contains(value.count) else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func makeTopic() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let suffix = String((0..<12).map { _ in alphabet.randomElement() ?? "a" })
        return "slawbot-\(suffix)"
    }

    /// Accepts either a bare server (`https://ntfy.sh`) or a full topic URL
    /// copied out of the ntfy app (`https://ntfy.sh/my-topic`). The path only
    /// becomes the topic when no topic is set, so a self-hosted base path still
    /// works when the topic is explicit.
    static func split(server: String, topic: String) -> (server: String, topic: String) {
        var serverValue = server.trimmed
        var topicValue = topic.trimmed
        if serverValue.isEmpty { serverValue = defaultServer }
        if !serverValue.lowercased().hasPrefix("http") { serverValue = "https://" + serverValue }
        guard var components = URLComponents(string: serverValue),
              let host = components.host, !host.isEmpty else {
            return (defaultServer, topicValue)
        }
        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if topicValue.isEmpty && !path.isEmpty {
            topicValue = path
            components.path = ""
            components.query = nil
            components.fragment = nil
        }
        var base = components.url?.absoluteString ?? "https://\(host)"
        while base.hasSuffix("/") { base.removeLast() }
        return (base, topicValue)
    }
}
