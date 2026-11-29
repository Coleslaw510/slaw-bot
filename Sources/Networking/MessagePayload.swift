import Foundation

enum MessagePayload {
    /// Text the agent can read, plus image blocks for vision models.
    /// Remote paths are absolute sandbox paths from a successful upload.
    static func blocks(
        text: String,
        attachments: [PendingAttachment],
        remotePaths: [String],
        sandboxMisses: [String]
    ) -> [[String: Any]] {
        var lines: [String] = []
        let typed = text.trimmed
        lines.append(typed.isEmpty ? "Please look at the attached files." : typed)
        if !remotePaths.isEmpty {
            lines.append("Attached files are in the sandbox. Please open them:")
            lines.append(contentsOf: remotePaths.map { "- \($0)" })
        }
        if !sandboxMisses.isEmpty {
            lines.append(
                "These photos are included in the message but were not copied into the sandbox "
                    + "because the runtime port was unreachable: "
                    + sandboxMisses.joined(separator: ", ")
            )
        }

        var blocks: [[String: Any]] = [
            ["type": "text", "text": lines.joined(separator: "\n\n")]
        ]
        for attachment in attachments where attachment.isImage {
            let encoded = attachment.data.base64EncodedString()
            blocks.append([
                "type": "image",
                "image_urls": ["data:\(attachment.mime);base64,\(encoded)"]
            ])
        }
        return blocks
    }

    static func sandboxPath(for attachment: PendingAttachment) -> String {
        let name = safeName(attachment.name)
        let prefix = String(attachment.id.uuidString.prefix(8)).lowercased()
        return "/workspace/uploads/\(prefix)-\(name)"
    }

    static func safeName(_ raw: String) -> String {
        let base = raw.split(separator: "/").last.map(String.init) ?? "file"
        let cleaned = base.unicodeScalars.map { scalar -> Character in
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
            return allowed.contains(scalar) ? Character(scalar) : "_"
        }
        let name = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        if name.isEmpty { return "file" }
        return String(name.prefix(80))
    }
}
