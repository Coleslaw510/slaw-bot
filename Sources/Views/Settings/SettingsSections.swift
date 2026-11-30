import SwiftUI

struct ServerHeaderCard: View {
    let reachable: Bool
    let host: String
    let serverURL: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                GlassAvatar(seed: "server", symbol: "network", size: 52)
                Circle()
                    .fill(reachable ? Theme.green : Theme.red)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().stroke(Theme.backgroundTop, lineWidth: 2.5))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(reachable ? "Server connected" : "Server offline")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(host)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Text(serverURL)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(16)
        .card(radius: 26)
    }
}

struct ConnectionSettingsCard: View {
    @Binding var serverURL: String
    @Binding var token: String
    @Binding var runtimeOverride: String

    let isSaving: Bool
    let status: String?
    let statusIsSuccess: Bool
    let onSave: () -> Void
    let onTest: () -> Void
    let onReset: () -> Void

    var body: some View {
        SectionCard(title: "Connection", subtitle: "Where Slaw Bot talks to OpenHands.") {
            VStack(spacing: 13) {
                SettingsField(
                    label: "SERVER URL",
                    placeholder: "http://192.168.1.10:3000",
                    text: $serverURL,
                    keyboard: .URL,
                    footer: "Include the port, for example http://localhost:3000"
                )
                SettingsField(
                    label: "ACCESS TOKEN",
                    placeholder: "Optional for a local server",
                    text: $token,
                    secure: true,
                    footer: "Needed for OpenHands Cloud or a protected server."
                )
                SettingsField(
                    label: "RUNTIME HOST",
                    placeholder: "Auto",
                    text: $runtimeOverride,
                    keyboard: .URL,
                    footer: "Optional. Use {port} for the sandbox port, for example runtime.example.com:{port}. Leave empty to derive it from the server."
                )

                HStack(spacing: 10) {
                    SettingsActionButton(
                        title: "Save & reconnect",
                        systemImage: "arrow.clockwise",
                        prominent: true,
                        isLoading: isSaving,
                        action: onSave
                    )
                    SettingsActionButton(
                        title: "Test runtime",
                        systemImage: "bolt.horizontal",
                        action: onTest
                    )
                }

                if let status {
                    SettingsStatusLine(message: status, success: statusIsSuccess)
                }

                Button("Reset local settings", action: onReset)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

struct ModelSettingsCard: View {
    @Binding var model: String
    @Binding var apiKey: String
    @Binding var baseURL: String

    let keyIsSet: Bool
    let isSaving: Bool
    let onPick: () -> Void
    let onSave: () -> Void

    var body: some View {
        SectionCard(title: "Model & keys", subtitle: "Used for new sandboxes.") {
            VStack(spacing: 13) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("ACTIVE MODEL")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.9)
                            .foregroundStyle(Theme.textTertiary)
                        Text(model.isEmpty ? "Not set" : model)
                            .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Change", action: onPick)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .padding(12)
                .glassField(radius: 14)

                SettingsField(
                    label: "LLM API KEY",
                    placeholder: keyIsSet ? "••••••••  (set)" : "Paste a key",
                    text: $apiKey,
                    secure: true,
                    footer: "Leave blank to keep the key already stored on the server."
                )
                SettingsField(
                    label: "BASE URL",
                    placeholder: "Provider base URL (optional)",
                    text: $baseURL,
                    keyboard: .URL,
                    footer: "Optional. Leave blank for the provider default; DeepSeek reasoning uses /beta."
                )

                HStack(spacing: 8) {
                    Image(systemName: keyIsSet ? "checkmark.seal.fill" : "exclamationmark.seal")
                        .font(.system(size: 11))
                        .foregroundStyle(keyIsSet ? Theme.green : Theme.amber)
                    Text(keyIsSet ? "An API key is stored on the server" : "No API key stored yet")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                }

                SettingsActionButton(
                    title: "Save model settings",
                    systemImage: "checkmark",
                    prominent: true,
                    isLoading: isSaving,
                    action: onSave
                )
            }
        }
    }
}


struct MemoryCard: View {
    @Binding var content: String
    let isSaving: Bool
    let onSave: () -> Void
    var body: some View {
        SectionCard(title: "Memory", subtitle: "Facts Slaw should remember about you.") {
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $content)
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 150)
                    .padding(8)
                    .glassField(radius: 14)
                Text("Say ‘remember that…’ in chat or edit this Markdown directly.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                SettingsActionButton(
                    title: "Save memory",
                    systemImage: "brain",
                    prominent: true,
                    isLoading: isSaving,
                    action: onSave
                )
            }
        }
    }
}

struct SecretsLinkCard: View {
    let count: Int

    var body: some View {
        SectionCard(title: "Secrets") {
            NavigationLink {
                SecretsView()
            } label: {
                SettingsLinkRow(
                    icon: "key.fill",
                    title: "Custom secrets",
                    subtitle: "API keys for the agent",
                    value: "\(count)"
                )
            }
            .buttonStyle(.plain)
        }
    }
}
