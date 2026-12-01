import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss

    @State var serverDraft = ""
    @State var tokenDraft = ""
    @State var runtimeDraft = ""
    @State var modelDraft = ""
    @State var apiKeyDraft = ""
    @State var baseURLDraft = ""
    @State var didLoad = false
    @State var isSavingConnection = false
    @State var isSavingModel = false
    @State var isSavingMemory = false
    @State var memoryDraft = ""
    @State var status: String?
    @State var statusIsSuccess = false
    @State var showModelPicker = false
    @State var showNewProfile = false
    @State var editProfileTarget: LLMProfile?
    @State var deleteProfileName: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(spacing: 14) {
                        ServerHeaderCard(reachable: store.isReachable, host: host, serverURL: store.serverURL)

                        if let status { SettingsStatusLine(message: status, success: statusIsSuccess) }

                        AppearanceCard(mode: $store.appearance)

                        BubbleColorCard(color: $store.bubbleColor)

                        BubbleColorPreview(color: store.bubbleColor)

                        NotifyCard(notify: store.notify)
                        MemoryCard(content: $memoryDraft, isSaving: isSavingMemory, onSave: saveMemory)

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
                            model: $modelDraft, apiKey: $apiKeyDraft, baseURL: $baseURLDraft,
                            keyIsSet: keyIsSet, isSaving: isSavingModel,
                            onPick: { showModelPicker = true }, onSave: saveModel
                        )

                        ProfilesCard(
                            profiles: store.profiles,
                            activeProfile: store.activeProfile,
                            onActivate: activate,
                            onAdd: { showNewProfile = true },
                            onEdit: { editProfileTarget = $0 },
                            onDelete: { deleteProfileName = $0 }
                        )

                        SecretsLinkCard(count: store.secrets.count)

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
            .sheet(isPresented: $showNewProfile) {
                NewProfileView { message in
                    statusIsSuccess = true
                    status = message
                    syncModel(force: true)
                }
                .environmentObject(store)
            }
            .sheet(item: $editProfileTarget) { profile in
                NewProfileView(editing: profile) { message in
                    statusIsSuccess = true
                    status = message
                    syncModel(force: true)
                }
                .environmentObject(store)
            }
            .alert("Delete this profile?", isPresented: deleteProfilePresented) {
                Button("Delete", role: .destructive) {
                    if let name = deleteProfileName { deleteProfile(name) }
                    deleteProfileName = nil
                }
                Button("Cancel", role: .cancel) { deleteProfileName = nil }
            } message: {
                Text("Open conversations keep their model, but new chats cannot pick it again.")
            }
        }
    }

    var deleteProfilePresented: Binding<Bool> {
        Binding(get: { deleteProfileName != nil }, set: { if !$0 { deleteProfileName = nil } })
    }

    var keyIsSet: Bool {
        store.settings?.llmApiKeySet == true || store.profile(named: store.activeProfile)?.apiKeySet == true
    }

    var host: String {
        guard let url = store.baseURL else { return store.serverURL }
        if let port = url.port { return "\(url.host ?? ""):\(port)" }
        return url.host ?? store.serverURL
    }
}
