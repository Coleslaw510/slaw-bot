import SwiftUI

struct DeepInfraBalanceCard: View {
    @EnvironmentObject private var store: DeepInfraStore

    var body: some View {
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
}
