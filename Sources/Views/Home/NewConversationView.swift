import SwiftUI

struct NewConversationView: View {
    let onCreated: (Conversation) -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var prompt = ""
    @State private var profileName: String?
    @State private var isStarting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("A fresh sandbox, ready when you are.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)

                        titleField
                        promptEditor
                        profilePicker

                        if let error {
                            ErrorBanner(message: error)
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 110)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("New conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .disabled(isStarting)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
            .interactiveDismissDisabled(isStarting)
            .task {
                if store.settings == nil { await store.loadSettings() }
                if profileName == nil {
                    profileName = ConversationModelChoice.newChatProfile
                        ?? store.activeProfile
                        ?? store.profiles.first?.name
                }
            }
        }
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 7) {
            fieldLabel("TITLE")
            TextField("Optional name", text: $title)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
                .glassField()
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 7) {
            fieldLabel("WHAT SHOULD IT DO?")
            ZStack(alignment: .topLeading) {
                if prompt.isEmpty {
                    Text("Describe the task, paste an error, or ask a question…")
                        .font(.system(size: 15.5))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $prompt)
                    .font(.system(size: 15.5))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 160)
            }
            .glassField()
        }
    }

    private var profilePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("MODEL")
            if store.profiles.isEmpty {
                Text("No profiles yet. Add one in Settings to pick a model and key.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.profiles) { profile in
                            profileChip(profile)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                Text(selectedModelLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func profileChip(_ profile: LLMProfile) -> some View {
        let selected = profile.name == profileName
        return Button {
            profileName = profile.name
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                    }
                    Text(profile.name)
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(selected ? Theme.backgroundTop : Theme.textPrimary)
                Text(shortModel(profile.model))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(selected ? Theme.backgroundTop.opacity(0.7) : Theme.textTertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background {
                if selected { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent) }
            }
            .glassRounded(16)
        }
        .buttonStyle(PressableStyle())
    }

    private var startBar: some View {
        VStack(spacing: 10) {
            if isStarting {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.textPrimary)
                    Text(store.createStage.isEmpty ? "Starting" : store.createStage)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button {
                start()
            } label: {
                HStack(spacing: 8) {
                    if !isStarting {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(isStarting ? "Starting sandbox" : "Start conversation")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .foregroundStyle(Theme.backgroundTop)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Capsule().fill(Theme.accent))
                .shadow(color: .black.opacity(0.22), radius: 16, x: 0, y: 8)
            }
            .buttonStyle(PressableStyle())
            .disabled(isStarting)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private var selectedModelLine: String {
        let model = store.modelName(for: profileName)
        return model.isEmpty ? "No model selected" : model
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Theme.textTertiary)
    }

    private func shortModel(_ model: String?) -> String {
        guard let model, !model.isEmpty else { return "default" }
        return model.split(separator: "/").last.map(String.init) ?? model
    }

    private func start() {
        guard !isStarting else { return }
        isStarting = true
        error = nil
        ConversationModelChoice.newChatProfile = profileName
        Task {
            do {
                let conversation = try await store.createConversation(
                    title: title,
                    prompt: prompt,
                    model: store.modelName(for: profileName),
                    profile: profileName
                )
                onCreated(conversation)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                isStarting = false
            }
        }
    }
}
