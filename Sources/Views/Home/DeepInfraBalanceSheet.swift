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
                        balanceCard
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

    private var balanceCard: some View {
        SectionCard(title: "Balance", subtitle: "DeepInfra spend this month") {
            VStack(alignment: .leading, spacing: 12) {
                if !store.hasKey {
                    Text("Add your DeepInfra API key to read usage, then set a starting balance.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                } else if let error = store.error {
                    ErrorBanner(message: error, retryTitle: "Retry") {
                        Task { await store.refresh() }
                    }
                    // Still show what the manual balance can tell the user.
                    fallbackBalance(spend: nil)
                } else if let usage = store.usage {
                    if usage.current == nil {
                        Text("No usage returned for this account yet.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                        fallbackBalance(spend: nil)
                    } else {
                        headline(usage)
                        if !usage.topItems.isEmpty {
                            Divider().overlay(Theme.stroke)
                            ForEach(Array(usage.topItems.enumerated()), id: \.offset) { _, item in
                                usageRow(item)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.balance == nil ? Theme.amber : Theme.green)
                            .frame(width: 6, height: 6)
                        Text(store.isEstimated ? "Estimated from your starting balance" : "Reported by DeepInfra")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if let updated = store.lastUpdated {
                            Text(updated.relativeShort)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.7)
                        Text("Loading usage…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if store.hasKey {
                    SettingsActionButton(
                        title: "Refresh",
                        systemImage: "arrow.clockwise",
                        isLoading: store.isLoading
                    ) {
                        Task { await store.refresh() }
                    }
                }
            }
        }
    }

    /// Shown when usage could not be read: the starting balance is still the
    /// best number the user has, so display it plainly rather than a blank card.
    @ViewBuilder
    private func fallbackBalance(spend: Double?) -> some View {
        if let starting = store.startingBalance {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("STARTING BALANCE")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(Theme.textTertiary)
                    Text(spend.map { "\(DeepInfraStore.money($0)) used so far" } ?? "Usage not available")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(DeepInfraStore.money(starting - (spend ?? 0)))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
    }

    private func headline(_ usage: DeepInfraUsage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("BALANCE")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Text(store.balance.map(DeepInfraStore.money) ?? "—")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            HStack(spacing: 18) {
                detail("Used in \(usage.current?.period ?? "month")", DeepInfraStore.money(usage.currentDollars))
                if let starting = store.startingBalance {
                    detail("Started with", DeepInfraStore.money(starting))
                }
            }
        }
    }

    private func usageRow(_ item: DeepInfraUsageItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(item.label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(DeepInfraStore.money(item.costDollars))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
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
