import Foundation

/// The reply placeholder shown after a message is sent, so the thread never
/// sits silent while the agent starts. It is local only: it is dropped when the
/// real reply arrives, and it is never saved to history.
enum ReplyIndicator {
    /// Three dots while the message is still uploading, then one short line
    /// once the agent has it and is working.
    static let acknowledgement = "On it — working on this now."
    /// A stuck "running" status on an old chat must not add a line under its
    /// last message forever, so only a recent turn gets the placeholder.
    private static let freshness: TimeInterval = 900

    static func make(
        timeline: [TimelineItem],
        pending: [MessageItem],
        events: [RawEvent],
        conversationId: String,
        isExecuting: Bool,
        now: Date = Date()
    ) -> MessageItem? {
        guard let turn = latestUserTurn(timeline: timeline, pending: pending) else { return nil }
        let sending = pending.contains { $0.id == turn.id && $0.isPending }
        guard sending || isExecuting else { return nil }
        let at = turn.timestamp ?? .distantPast
        guard sending || now.timeIntervalSince(at) < freshness else { return nil }
        // A reply (message or finish action) or an error closes the turn. Tool
        // steps do not, because the activity card is the detail and this line is
        // the reassurance.
        let answered = events.contains { event in
            event.timestamp >= at
                && ((event.isMessage && event.role != "user")
                    || event.humanText != nil
                    || event.errorText != nil)
        }
        guard !answered else { return nil }

        return MessageItem(
            id: "reply-indicator-\(conversationId)",
            role: "assistant",
            text: sending ? "" : acknowledgement,
            timestamp: now,
            isPending: false,
            isTyping: true
        )
    }

    private static func latestUserTurn(
        timeline: [TimelineItem],
        pending: [MessageItem]
    ) -> MessageItem? {
        if let queued = pending.last {
            return queued
        }
        return timeline.reversed().compactMap { item -> MessageItem? in
            guard case .message(let message) = item, message.isUser, !message.isTyping else {
                return nil
            }
            return message
        }.first
    }
}
