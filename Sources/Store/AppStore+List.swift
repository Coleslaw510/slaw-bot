import Foundation

extension AppStore {
    func publish(_ items: [Conversation], announceNew: Bool = true) {
        conversations = items.sorted { lhs, rhs in
            if lhs.isExecuting != rhs.isExecuting { return lhs.isExecuting }
            if lhs.status.isActive != rhs.status.isActive { return lhs.status.isActive }
            return lhs.updatedDate > rhs.updatedDate
        }
        unread.reconcile(
            conversations,
            previews: previews.entries,
            openChatId: openChatId,
            announceNew: announceNew
        )
        notify.track(conversations, serverURL: serverURL)
    }

    func loadRest(first: [Conversation], after pageId: String?, epoch: Int) async {
        guard let client else { return }
        let rest = await client.loadRemainingConversations(after: pageId)
        guard epoch == listEpoch else { return }
        olderPageId = rest.nextPageId
        let combined = first + rest.items
        if rest.nextPageId == nil {
            publish(combined, announceNew: false)
        } else {
            publish(merge(combined, replacing: false), announceNew: false)
        }
    }

    /// `replacing` drops conversations missing from this page. Silent polls
    /// only have the newest page, so they update in place and keep older rows.
    func merge(_ incoming: [Conversation], replacing: Bool) -> [Conversation] {
        if replacing { return incoming }
        var byID: [String: Conversation] = [:]
        for item in conversations { byID[item.id] = item }
        for item in incoming { byID[item.id] = item }
        return Array(byID.values)
    }
}
