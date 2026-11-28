import SwiftUI

struct SecretsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var showAdd = false
    @State private var deleteTarget: SecretItem?
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Secrets are stored on your OpenHands server. Values can be written, but never read back.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 4)

                    if let error {
                        ErrorBanner(message: error, retryTitle: "Retry") {
                            Task { await load() }
                        }
                    }

                    if isLoading && store.secrets.isEmpty {
                        ProgressView().tint(Theme.accent).frame(maxWidth: .infinity).padding(.vertical, 50)
                    } else if store.secrets.isEmpty {
                        EmptyStateView(
                            seed: "hands-secrets",
                            title: "No secrets yet",
                            message: "Add an API key or token for the agent to use in its sandbox.",
                            actionTitle: "Add a secret"
                        ) { showAdd = true }
                    } else {
                        SectionCard(title: "Custom secrets", subtitle: "\(store.secrets.count) saved") {
                            VStack(spacing: 0) {
                                ForEach(store.secrets) { secret in
                                    row(secret)
                                    if secret.id != store.secrets.last?.id {
                                        Divider().overlay(Theme.stroke)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Secrets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .task { await load() }
        .sheet(isPresented: $showAdd) {
            AddSecretSheet { _ = await store.loadSecrets() }
                .environmentObject(store)
        }
        .alert("Delete this secret?", isPresented: deletePresented, presenting: deleteTarget) { secret in
            Button("Delete \(secret.name)", role: .destructive) {
                Task { await delete(secret) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { secret in
            Text("The agent will no longer be able to use \(secret.name).")
        }
    }

    private func row(_ secret: SecretItem) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "key.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Theme.amber.opacity(0.1)))
            VStack(alignment: .leading, spacing: 2) {
                Text(secret.name)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                if let description = secret.description, !description.isEmpty {
                    Text(description)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                deleteTarget = secret
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.red.opacity(0.8))
                    .padding(6)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )
    }

    private func load() async {
        isLoading = true
        error = nil
        error = await store.loadSecrets()
        isLoading = false
    }

    private func delete(_ secret: SecretItem) async {
        do {
            try await store.deleteSecret(secret)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AddSecretSheet: View {
    let onSaved: () async -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var value = ""
    @State private var description = ""
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        SettingsField(
                            label: "NAME",
                            placeholder: "GITHUB_TOKEN",
                            text: $name,
                            footer: "Use the environment variable name the agent should read."
                        )
                        SettingsField(
                            label: "VALUE",
                            placeholder: "Paste the secret",
                            text: $value,
                            secure: true
                        )
                        SettingsField(
                            label: "DESCRIPTION",
                            placeholder: "Optional note",
                            text: $description
                        )
                        if let error {
                            ErrorBanner(message: error)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Add secret")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving" : "Save") { save() }
                        .fontWeight(.semibold)
                        .foregroundStyle(canSave ? Theme.accent : Theme.textTertiary)
                        .disabled(!canSave || isSaving)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var canSave: Bool {
        !name.trimmed.isEmpty && !value.isEmpty
    }

    private func save() {
        guard canSave else { return }
        isSaving = true
        error = nil
        Task {
            do {
                try await store.createSecret(
                    name: name.trimmed,
                    value: value,
                    description: description
                )
                await onSaved()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                isSaving = false
            }
        }
    }
}
