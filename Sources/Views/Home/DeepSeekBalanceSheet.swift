import SwiftUI

struct DeepSeekChip: View {
    let title: String
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                if isLoading {
                    ProgressView()
                        .tint(Theme.textSecondary)
                        .scaleEffect(0.6)
                } else {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(Theme.chipFill)
                    .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
            )
        }
        .buttonStyle(PressableStyle())
    }
}

struct DeepSeekBalanceSheet: View {
    @EnvironmentObject private var deepseek: DeepSeekStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var keyDraft = ""
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(spacing: 14) {
                        balanceCard
                        keyCard
                        linkCard
                    }
                    .padding(20)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("DeepSeek balance")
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
                    keyDraft = deepseek.apiKey
                }
                await deepseek.refreshIfNeeded()
            }
        }
    }

    private var balanceCard: some View {
        SectionCard(title: "Balance", subtitle: "Read from api.deepseek.com") {
            VStack(alignment: .leading, spacing: 12) {
                if !deepseek.hasKey {
                    Text("Add your DeepSeek API key to see your balance here.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                } else if let error = deepseek.error {
                    ErrorBanner(message: error, retryTitle: "Retry") {
                        Task { await deepseek.refresh() }
                    }
                } else if let balance = deepseek.balance {
                    if balance.balanceInfos.isEmpty {
                        Text("No balance information returned.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(balance.balanceInfos) { info in
                            balanceRow(info)
                            if info.id != balance.balanceInfos.last?.id {
                                Divider().overlay(Theme.stroke)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(balance.isAvailable ? Theme.green : Theme.amber)
                            .frame(width: 6, height: 6)
                        Text(balance.isAvailable ? "Available to use" : "Balance unavailable")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if let updated = deepseek.lastUpdated {
                            Text(updated.relativeShort)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.7)
                        Text("Loading balance…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if deepseek.hasKey {
                    SettingsActionButton(
                        title: "Refresh balance",
                        systemImage: "arrow.clockwise",
                        isLoading: deepseek.isLoading
                    ) {
                        Task { await deepseek.refresh() }
                    }
                }
            }
        }
    }

    private func balanceRow(_ info: DeepSeekBalanceInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(info.currency.uppercased())
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Text(info.displayTotal)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            HStack(spacing: 14) {
                detail("Topped up", info.symbol + info.toppedUpBalance)
                detail("Granted", info.symbol + info.grantedBalance)
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var keyCard: some View {
        SectionCard(title: "API key", subtitle: "Stored only on this device, in the Keychain.") {
            VStack(spacing: 12) {
                SettingsField(
                    label: "DEEPSEEK API KEY",
                    placeholder: deepseek.hasKey ? "••••••••  (set)" : "sk-…",
                    text: $keyDraft,
                    secure: true,
                    footer: "Create a key at platform.deepseek.com → API keys. The balance endpoint accepts the same key that runs your models."
                )
                HStack(spacing: 10) {
                    SettingsActionButton(
                        title: "Save & refresh",
                        systemImage: "checkmark",
                        prominent: true,
                        isLoading: deepseek.isLoading
                    ) {
                        Task { await deepseek.saveKey(keyDraft) }
                    }
                    if deepseek.hasKey {
                        SettingsActionButton(
                            title: "Forget",
                            systemImage: "trash",
                            destructive: true
                        ) {
                            deepseek.signOut()
                            keyDraft = ""
                        }
                    }
                }
            }
        }
    }

    private var linkCard: some View {
        SectionCard(title: "Usage", subtitle: "Full history and invoices live on the web.") {
            Button {
                openURL(DeepSeekClient.usageURL)
            } label: {
                SettingsLinkRow(
                    icon: "safari.fill",
                    title: "Open DeepSeek usage",
                    subtitle: "platform.deepseek.com/usage"
                )
            }
            .buttonStyle(.plain)
        }
    }
}
