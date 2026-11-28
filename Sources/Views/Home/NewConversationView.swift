import SwiftUI

struct NewConversationView: View {
    let onCreated: (Conversation) -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var prompt = ""
    @State private var isStarting = false
    @State private var error: String?

    private let suggestions = [
        "Explain this codebase",
        "Fix the failing tests",
        "Build a small feature"
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("A fresh sandbox, ready when you are.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)

                        titleField
                        promptEditor
                        suggestionsView
                        modelChip

                        if let error {
                            ErrorBanner(message: error)
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 100)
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
            }
        }
        .preferredColorScheme(.dark)
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("TITLE")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            TextField("Optional name", text: $title)
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(fieldBackground)
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("WHAT SHOULD IT DO?")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            ZStack(alignment: .topLeading) {
                if prompt.isEmpty {
                    Text("Describe the task, paste an error, or ask a question…")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $prompt)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 170)
            }
            .background(fieldBackground)
        }
    }

    private var suggestionsView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        prompt = suggestion
                    } label: {
                        Text(suggestion)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.white.opacity(0.055)))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private var modelChip: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(shortModel)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text("uses your active profile")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.accent.opacity(0.07))
        )
    }

    private var startBar: some View {
        VStack(spacing: 10) {
            if isStarting {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.accent)
                    Text(store.createStage.isEmpty ? "Starting" : store.createStage)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button {
                start()
            } label: {
                HStack(spacing: 8) {
                    if !isStarting {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                    Text(isStarting ? "Starting sandbox" : "Start conversation")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Theme.backgroundTop)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: [Theme.accent, Theme.accentWarm],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                )
                .shadow(color: Theme.accent.opacity(0.3), radius: 18, x: 0, y: 8)
            }
            .buttonStyle(PressableStyle())
            .disabled(isStarting)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [Theme.backgroundBottom.opacity(0), Theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }

    private var shortModel: String {
        let model = store.activeModel
        return model.split(separator: "/").last.map(String.init) ?? model
    }

    private func start() {
        guard !isStarting else { return }
        isStarting = true
        error = nil
        Task {
            do {
                let conversation = try await store.createConversation(
                    title: title,
                    prompt: prompt,
                    model: nil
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
