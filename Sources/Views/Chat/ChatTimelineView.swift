import SwiftUI

struct ChatTimelineView: View {
    @ObservedObject var chat: ChatStore
    let emptyMessage: String
    let bubbleColor: ChatBubbleColor
    let onRetryHistory: () -> Void
    @Binding var isPinnedToBottom: Bool
    let forceScroll: Int

    var body: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ChatBanners(
                            status: chat.conversation.status,
                            retryCount: chat.retryCount,
                            isLive: chat.isLive,
                            errorMessage: chat.errorMessage,
                            onResume: { Task { await chat.resume() } },
                            onRetry: { Task { await chat.reload() } },
                            onDismissError: { chat.errorMessage = nil }
                        )

                        if chat.isLoading && chat.timeline.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView().tint(Theme.accent)
                                Spacer()
                            }
                            .padding(.vertical, 50)
                        } else if chat.historyUnavailable && chat.timeline.isEmpty && !chat.isWorking {
                            EmptyStateView(
                                seed: chat.conversation.id,
                                title: "Couldn't load this chat",
                                message: "The server sent no history and the sandbox is not reachable. "
                                    + "Check the runtime host in Settings, then try again.",
                                actionTitle: "Try again",
                                action: onRetryHistory
                            )
                        } else if chat.timeline.isEmpty && !chat.isWorking {
                            EmptyStateView(
                                seed: chat.conversation.id,
                                title: "Say hello",
                                message: emptyMessage
                            )
                        }

                        ForEach(chat.timeline) { item in
                            row(item).id(item.id)
                        }

                        if chat.activity.showsCard {
                            ActivityCard(activity: chat.activity)
                                .id("working")
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: BottomEdgeKey.self,
                                        value: geo.frame(in: .named("chatScroll")).maxY
                                    )
                                }
                            )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .coordinateSpace(name: "chatScroll")
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await chat.reload() }
                .onPreferenceChange(BottomEdgeKey.self) { maxY in
                    let pinned = maxY <= outer.size.height + 90
                    if pinned != isPinnedToBottom { isPinnedToBottom = pinned }
                }
                .onChange(of: chat.timeline.last?.id) { _, _ in
                    guard isPinnedToBottom else { return }
                    scroll(proxy, animated: true)
                }
                .onChange(of: chat.timeline.last?.isTyping ?? false) { _, typing in
                    guard typing, isPinnedToBottom else { return }
                    scroll(proxy, animated: true)
                }
                .onChange(of: chat.activity.headline) { _, _ in
                    guard isPinnedToBottom else { return }
                    scroll(proxy, animated: true)
                }
                .onChange(of: chat.activity.phase) { _, _ in
                    guard isPinnedToBottom else { return }
                    scroll(proxy, animated: true)
                }
                .onChange(of: forceScroll) { _, _ in
                    isPinnedToBottom = true
                    scroll(proxy, animated: true)
                }
                .onChange(of: chat.isLoading) { _, loading in
                    guard !loading else { return }
                    landOnLatest(proxy)
                }
                .onChange(of: chat.timeline.isEmpty) { _, empty in
                    guard !empty else { return }
                    landOnLatest(proxy)
                }
                .onAppear { landOnLatest(proxy) }
            }
        }
    }

    @ViewBuilder
    private func row(_ item: TimelineItem) -> some View {
        switch item {
        case .message(let message):
            MessageBubble(
                message: message,
                avatarSeed: chat.conversation.id,
                bubbleColor: bubbleColor
            )
        case .tool(let tool):
            ToolRowView(item: tool)
        case .error(let error):
            ErrorBanner(message: error.text)
        }
    }

    /// Opening a conversation should land on the newest message, not the top.
    /// Two passes because the first happens before lazy rows are laid out.
    private func landOnLatest(_ proxy: ScrollViewProxy) {
        guard !chat.timeline.isEmpty else { return }
        isPinnedToBottom = true
        scroll(proxy, animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard isPinnedToBottom else { return }
            scroll(proxy, animated: false)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }
}

private struct BottomEdgeKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
