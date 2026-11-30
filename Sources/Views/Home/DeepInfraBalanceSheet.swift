import SwiftUI

struct DeepInfraBalanceSheet: View {
    @EnvironmentObject private var store: DeepInfraStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var keyDraft = ""
    @State private var balanceDraft = ""
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(spacing: 14) {
                        DeepInfraBalanceCard()
                        startingBalanceCard
                        keyCard
                        linkCard
                    }
                    .padding(20)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("DeepInfra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.backgroundTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.accent)
                }
            }
            .task {
                if !didLoad {
                    didLoad = true
                    keyDraft = store.apiKey
                    balanceDraft = store.startingBalanceText
                }
                await store.refreshIfNeeded()
            }
        }
    }

    private var startingBalanceCard: some View {
        SectionCard(
            title: "Starting balance",
            subtitle: "No balance endpoint exists, so the app subtracts this month's spend from this number."
        ) {
            VStack(spacing: 12) {
                SettingsField(
                    label: "BALANCE WHEN YOU LAST TOPPED UP (USD)",
                    placeholder: "20.00",
                    text: $balanceDraft,
                    keyboard: .decimalPad,
                    footer: "Update it each time you add money. Saved on this device only."
                )
                SettingsActionButton(title: "Save", systemImage: "checkmark", prominent: true) {
                    store.saveStartingBalance(balanceDraft)
                }
            }
        }
    }

    private var keyCard: some View {
        SectionCard(title: "API key", subtitle: "Stored only on this device, in the Keychain.") {
            VStack(spacing: 12) {
                SettingsField(
                    label: "DEEPINFRA API KEY",
                    placeholder: store.hasKey ? "••••••••  (set)" : "…",
                    text: $keyDraft,
                    secure: true,
                    footer: "Create a key at deepinfra.com → API keys. Reading usage needs the billing:read scope."
                )
                HStack(spacing: 10) {
                    SettingsActionButton(
                        title: "Save & refresh",
                        systemImage: "checkmark",
                        prominent: true,
                        isLoading: store.isLoading
                    ) {
                        Task { await store.saveKey(keyDraft) }
                    }
                    if store.hasKey {
                        SettingsActionButton(
                            title: "Forget",
                            systemImage: "trash",
                            destructive: true
                        ) {
                            store.signOut()
                            keyDraft = ""
                        }
                    }
                }
            }
        }
    }

    private var linkCard: some View {
        SectionCard(title: "Usage", subtitle: "Invoices and full history live on the web.") {
            Button {
                openURL(DeepInfraClient.usageURL)
            } label: {
                SettingsLinkRow(
                    icon: "safari.fill",
                    title: "Open DeepInfra usage",
                    subtitle: "deepinfra.com/dash/usage"
                )
            }
            .buttonStyle(.plain)
        }
    }
}
