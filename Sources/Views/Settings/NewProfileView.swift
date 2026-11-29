import SwiftUI

struct NewProfileView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let editing: LLMProfile?
    let onSaved: (String) -> Void

    @State private var name: String
    @State private var model: String
    @State private var apiKey = ""
    @State private var baseURL: String
    @State private var makeActive: Bool
    @State private var isSaving = false
    @State private var error: String?
    @State private var showModelPicker = false

    init(editing: LLMProfile? = nil, onSaved: @escaping (String) -> Void) {
        self.editing = editing
        self.onSaved = onSaved
        _name = State(initialValue: editing?.name ?? "")
        _model = State(initialValue: editing?.model ?? "")
        _baseURL = State(initialValue: editing?.baseUrl ?? "")
        _makeActive = State(initialValue: editing == nil)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(editing == nil
                            ? "Save a model and key once, then choose this profile for any conversation."
                            : "Change the model, key or base URL. Leave the key blank to keep it.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)

                        SettingsField(
                            label: "PROFILE NAME",
                            placeholder: "Claude, DeepSeek, GPT-5…",
                            text: $name,
                            footer: editing == nil
                                ? "Letters, numbers, dashes and underscores work best."
                                : "The name is fixed. Delete and add a new profile to rename it."
                        )
                        .disabled(editing != nil)
                        .opacity(editing == nil ? 1 : 0.7)

                        modelRow

                        SettingsField(
                            label: "API KEY",
                            placeholder: "Paste the provider key",
                            text: $apiKey,
                            secure: true,
                            footer: "Stored on your server. Leave blank when editing to keep the saved key."
                        )

                        SettingsField(
                            label: "BASE URL",
                            placeholder: "Provider default",
                            text: $baseURL,
                            keyboard: .URL,
                            footer: "Optional. DeepSeek reasoning uses https://api.deepseek.com/beta"
                        )

                        Toggle(isOn: $makeActive) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Make this the active profile")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Used for new chats until you pick another.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        .tint(Theme.accent)
                        .padding(14)
                        .glassRounded(16)

                        if let error {
                            ErrorBanner(message: error)
                        }

                        SettingsActionButton(
                            title: isSaving ? "Saving" : "Save profile",
                            systemImage: "checkmark",
                            prominent: true,
                            isLoading: isSaving,
                            action: save
                        )
                        .disabled(!canSave || isSaving)
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("New profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .disabled(isSaving)
                }
            }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerView(selection: $model) { picked in
                    if baseURL.trimmed.isEmpty {
                        baseURL = Self.suggestedBaseURL(for: picked)
                    }
                }
                .environmentObject(store)
            }
            .task {
                if store.settings == nil { await store.loadSettings() }
                if model.isEmpty { model = store.activeModel }
            }
        }
    }

    private var modelRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MODEL")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(Theme.textTertiary)
            Button {
                showModelPicker = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Theme.textPrimary)
                    Text(model.isEmpty ? "Choose a model" : model)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(model.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassRounded(14)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var canSave: Bool {
        !name.trimmed.isEmpty && !model.trimmed.isEmpty
    }

    private func save() {
        guard canSave, !isSaving else { return }
        isSaving = true
        error = nil
        Task {
            do {
                let message = try await store.saveProfile(
                    name: name,
                    model: model,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    activate: makeActive
                )
                onSaved(message)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                isSaving = false
            }
        }
    }

    private static func suggestedBaseURL(for model: String) -> String {
        let value = model.lowercased()
        if value.hasPrefix("deepseek/") { return "https://api.deepseek.com/beta" }
        return ""
    }
}
