import Foundation

extension ChatStore {
    /// Shows a voice turn in the transcript. The talker answers these, so the
    /// sandbox never echoes them; both lines stay in `voiceMessages`.
    func appendVoiceTurn(prompt: String, reply: String) {
        let spoken = prompt.trimmed
        let answer = reply.trimmed
        guard !spoken.isEmpty, !answer.isEmpty else { return }
        let stamp = serverNow()
        voiceMessages.append(MessageItem(
            id: "voice-user-\(UUID().uuidString)",
            role: "user",
            text: spoken,
            timestamp: stamp,
            isPending: false,
            sequence: takeSequence()
        ))
        voiceMessages.append(MessageItem(
            id: "voice-reply-\(UUID().uuidString)",
            role: "assistant",
            text: answer,
            timestamp: stamp.addingTimeInterval(0.5),
            isPending: false,
            sequence: takeSequence()
        ))
        // Keep the transcript bounded: a long voice session must not grow the
        // timeline forever in one visit.
        if voiceMessages.count > 40 {
            voiceMessages.removeFirst(voiceMessages.count - 40)
        }
        rebuild()
    }

    func clearVoiceMessages() {
        guard !voiceMessages.isEmpty else { return }
        voiceMessages.removeAll()
        rebuild()
    }
}
