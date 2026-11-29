import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var serverDraft = ""
    @State private var tokenDraft = ""
    @State private var runtimeDraft = ""
    @State private var modelDraft = ""
    @State private var apiKeyDraft = ""
    @State private var baseURLDraft = ""
    @State private var didLoad = false
    @State private var isSavingConnection = false
    @State private var isSavingModel = false
    @State private var status: String?
    @State private var statusIsSuccess = false
    @State private var showModelPicker = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(spacing: 14) {
                        ServerHeaderCard(
                            reachable: store.isReachable,
                            host: host,
                            serverURL: store.serverURL
                        )

                        if let status {
                            SettingsStatusLine(message: status, success: statusIsSuccess)
                        }

                        AppearanceCard(mode: $store.appearance)

                        NotifyCard(notify: store.notify)

                        ConnectionSettingsCard(
                            serverURL: $serverDraft,
                            token: $tokenDraft,
                            runtimeOverride: $runtimeDraft,
                            isSaving: isSavingConnection,
                            status: status,
                            statusIsSuccess: statusIsSuccess,
                            onSave: saveConnection,
                            onTest: testRuntime,
                            onReset: reset
                        )

                        ModelSettingsCard(
                            model: $modelDraft,
                            apiKey: $apiKeyDraft,
                            baseURL: $baseURLDraft,
                            keyIsSet: keyIsSet,
                            isSaving: isSavingModel,
                            onPick: { showModelPicker = true },
                            onSave: saveModel
                        )

                        ProfilesCard(
                            profiles: store.profiles,
                            activeProfile: store.activeProfile,
                            onActivate: activate
                        )

                        SectionCard(title: "Secrets") {
                            NavigationLink {
                                SecretsView()
                            } label: {
                                SettingsLinkRow(
                                    icon: "key.fill",
                                    title: "Custom secrets",
                                    subtitle: "API keys for the agent",
                                    value: "\(store.secrets.count)"
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        AboutCard(serverHost: host)
                    }
                    .padding(20)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar{
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.accent)
                }
            }
            .task { await load() }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerView(selection: $modelDraft) { selected in
                    let oldProvider = modelDraft.split(separator: "/").first
                    let newProvider = selected.split(separator: "/").first
                    if let oldProvider, oldProvider != newProvider { baseURLDraft = "" }
                }
                    .environmentObject(store)
            }
        }
    }

    private var keyIsSet: Bool {
        if store.settings?.llmApiKeySet == true { return true }
        return store.profiles.first(where: { $0.name == store.activeProfile })?.apiKeySet == true
    }

    private var host: String {
        guard let url = store.baseURL else { return store.serverURL }
        if let port = url.port {
            return "\(url.host ?? ""):\(port)"
        }
        return url.host ?? store.serverURL
    }

    private func load() async {
        if !didLoad {
            didLoad = true
            serverDraft = store.serverURL
            tokenDraft = store.accessToken
            runtimeDraft = store.runtimeOverride
        }
        await store.loadSettings()
        _ = await store.loadSecrets()
        syncModel(force: false)
    }

    private func saveConnection() {
        isSavingConnection = true
        status = nil
        Task {
            await store.applyConnection(
                serverURL: serverDraft,
                token: tokenDraft,
                runtimeOverride: runtimeDraft
            )
            statusIsSuccess = store.isReachable
            status = store.isReachable
                ? "Connected to \(host)."
                : (store.lastError ?? "Could not reach the server.")
            isSavingConnection = false
            syncModel(force: true)
        }
    }

    private func testRuntime() {
        status = nil
        Task {
            let result = await store.testRuntime()
            status = result
            statusIsSuccess = result.localizedCaseInsensitiveContains("reachable")
        }
    }

    private func reset() {
        serverDraft = AppStore.defaultServerURL
        tokenDraft = ""
        runtimeDraft = ""
        saveConnection()
    }

    private func saveModel() {
        isSavingModel = true
        status = nil
        Task {
            do {
                try await store.saveLLM(
                    model: modelDraft,
                    apiKey: apiKeyDraft,
                    baseURL: baseURLDraft
                )
                apiKeyDraft = ""
                statusIsSuccess = true
                status = "Model settings saved."
                syncModel(force: true)
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
            isSavingModel = false
        }
    }

    private func activate(_ name: String) {
        status = nil
        Task {
            do {
                try await store.activateProfile(name)
                statusIsSuccess = true
                status = "Activated \(name)."
                syncModel(force: true)
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
        }
    }

    private func syncModel(force: Bool) {
        guard force || modelDraft.isEmpty else { return }
        modelDraft = store.settings?.activeModel
            ?? store.profiles.first(where: { $0.name == store.activeProfile })?.model
            ?? ""
        if force || baseURLDraft.isEmpty {
            let profileBase = store.profiles
                .first(where: { $0.name == store.activeProfile })?.baseUrl
            baseURLDraft = store.settings?.activeBaseURL ?? profileBase ?? ""
        }
    }
}
