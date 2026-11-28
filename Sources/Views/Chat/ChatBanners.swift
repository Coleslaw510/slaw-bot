import SwiftUI

struct ChatBanners: View {
    let status: RuntimeStatus
    let retryCount: Int
    let isLive: Bool
    let errorMessage: String?
    let onResume: () -> Void
    let onRetry: () -> Void
    let onDismissError: () -> Void

    var body: some View {
        if status == .starting {
            ChatBanner(
                icon: "hourglass",
                title: "Starting sandbox",
                message: "Hang tight. This usually takes a moment.",
                tint: Theme.accent
            )
        } else if status == .paused {
            ChatBanner(
                icon: "pause.fill",
                title: "Sandbox paused",
                message: "Resume it to continue this conversation.",
                actionTitle: "Resume",
                tint: Theme.amber,
                action: onResume
            )
        } else if status == .archived || status == .error {
            ChatBanner(
                icon: "exclamationmark.triangle",
                title: "Sandbox unavailable",
                message: "This sandbox is no longer running. Start a new conversation to continue working.",
                tint: Theme.red
            )
        }

        if retryCount >= 2 && !isLive && status == .running {
            ChatBanner(
                icon: "bolt.slash",
                title: "Slower refresh mode",
                message: "Live streaming is off because the sandbox port is unreachable. "
                    + "Replies still arrive by polling every couple of seconds.",
                actionTitle: "Retry",
                tint: Theme.amber,
                action: onRetry
            )
        }

        if let errorMessage {
            ErrorBanner(message: errorMessage, retryTitle: "Dismiss", retry: onDismissError)
        }
    }
}
