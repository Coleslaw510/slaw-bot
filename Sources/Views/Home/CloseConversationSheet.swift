import SwiftUI

struct CloseConversationSheet: View {
    let conversation: Conversation
    let close: () async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isClosing = false
    @State private var error: String?

    private var isArchived: Bool {
        conversation.status == .archived || conversation.status == .unknown
    }

    private var explanation: String {
        if isArchived {
            return "“\(conversation.displayTitle)” and its history will be deleted. "
                + "Its sandbox is already gone. This cannot be undone."
        }
        return "“\(conversation.displayTitle)” is deleted and its sandbox is released when "
            + "nothing else uses it. This cannot be undone."
    }

    private var buttonTitle: String {
        if isClosing { return isArchived ? "Deleting" : "Shutting down" }
        return isArchived ? "Delete conversation" : "Close and shut down"
    }

    var body: some View {
        VStack(spacing: 20) {
            CartoonAvatar(seed: conversation.id, size: 72)
            VStack(spacing: 7) {
                Text("Close conversation?")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(explanation)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let error {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.red)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 10) {
                Button {
                    isClosing = true
                    Task {
                        do {
                            try await close()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                            isClosing = false
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isClosing { ProgressView().tint(Theme.backgroundTop) }
                        Text(buttonTitle)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Theme.backgroundTop)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(Theme.red))
                }
                .buttonStyle(PressableStyle())
                .disabled(isClosing)

                Button("Keep it open") { dismiss() }
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .disabled(isClosing)
            }
        }
        .padding(24)
        .presentationDetents([.height(390)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.backgroundBottom)
    }
}
