import SwiftUI

struct ModelPickerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @Binding var selection: String
    let onSelect: (String) -> Void

    @State private var query = ""
    @State private var custom = ""
    @State private var models: [ModelOption] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var searchTask: Task<Void, Never>?

    init(selection: Binding<String>, onSelect: @escaping (String) -> Void) {
        _selection = selection
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                VStack(spacing: 12) {
                    searchField
                    customField
                    if let error {
                        ErrorBanner(message: error, retryTitle: "Retry") {
                            Task { await search() }
                        }
                        .padding(.horizontal, 16)
                    }
                    list
                }
            }
            .navigationTitle("Choose a model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .task { await search() }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField("Search verified models", text: $query)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassField(radius: 16)
        .padding(.horizontal, 16)
        .onChange(of: query) { _, value in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 320_000_000)
                guard !Task.isCancelled else { return }
                await search(query: value)
            }
        }
    }

    private var customField: some View {
        HStack(spacing: 9) {
            Image(systemName: "keyboard")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField("Or type a full model ID", text: $custom)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !custom.trimmed.isEmpty {
                Button("Use") {
                    let value = custom.trimmed
                    onSelect(value)
                    selection = value
                    dismiss()
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassField(radius: 14)
        .padding(.horizontal, 16)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if isLoading {
                    ProgressView().tint(Theme.accent).padding(.vertical, 50)
                } else if models.isEmpty {
                    Text("No models found. Type a full model ID above.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 50)
                } else {
                    ForEach(models) { model in
                        Button {
                            onSelect(model.id)
                            selection = model.id
                            dismiss()
                        } label: {
                            HStack(spacing: 11) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.name)
                                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(model.provider ?? "unknown provider")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                Spacer()
                                if model.id == selection {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                            .overlay(Theme.stroke)
                            .padding(.leading, 16)
                    }
                }
            }
        }
    }

    private func search(query: String? = nil) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            models = try await store.models(
                query: query ?? self.query,
                verifiedOnly: true
            )
        } catch {
            self.error = error.localizedDescription
        }
    }
}
