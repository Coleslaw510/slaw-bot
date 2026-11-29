import SwiftUI

struct ModelChip: View {
    let model: String

    private var short: String {
        model.split(separator: "/").last.map(String.init) ?? model
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "sparkles")
                .font(.system(size: 9.5, weight: .regular))
            Text(short)
                .font(.system(size: 10.5, design: .monospaced))
                .lineLimit(1)
                .frame(maxWidth: 92, alignment: .leading)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassCapsule()
        .accessibilityLabel("Model \(short). Tap to change.")
    }
}

/// Per-conversation model choice. The server records the switch, so the
/// conversation keeps this profile for every later turn.
struct ConversationModelSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let conversation: Conversation
    let selected: String?
    let onApplied: (Conversation) -> Void

    @State private var busy: String?
    @State private var error: String?

    private var canSwitch: Bool { conversation.status.canChat }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("This conversation keeps the profile you pick, even after you leave it.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 2)

                        if !canSwitch {
                            Text("Resume the sandbox to change the model.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.amber)
                                .padding(.horizontal, 2)
                        }

                        if store.profiles.isEmpty {
                            Text("No profiles yet. Add one in Settings.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                                .padding(.vertical, 30)
                                .frame(maxWidth: .infinity)
                        } else {
                            ForEach(store.profiles) { profile in
                                row(profile)
                            }
                        }

                        if let error {
                            ErrorBanner(message: error)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func row(_ profile: LLMProfile) -> some View {
        Button {
            choose(profile.name)
        } label: {
            HStack(spacing: 12) {
                GlassAvatar(seed: profile.name, initials: profile.name, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text(profile.model ?? "default model")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if busy == profile.name {
                    ProgressView().tint(Theme.textPrimary)
                } else if profile.name == selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            .padding(14)
            .card(radius: 22)
            .opacity(canSwitch ? 1 : 0.55)
        }
        .buttonStyle(PressableStyle())
        .disabled(!canSwitch || busy != nil)
    }

    private func choose(_ name: String) {
        guard name != selected else {
            dismiss()
            return
        }
        busy = name
        error = nil
        Task {
            do {
                let updated = try await store.switchProfile(conversation, to: name)
                onApplied(updated)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                busy = nil
            }
        }
    }
}
