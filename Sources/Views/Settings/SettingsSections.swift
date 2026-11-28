import SwiftUI

struct ServerHeaderCard: View {
    let reachable: Bool
    let host: String
    let serverURL: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                CartoonAvatar(seed: "hands-server", size: 52)
                Circle()
                    .fill(reachable ? Theme.green : Theme.red)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().stroke(Theme.backgroundTop, lineWidth: 2.5))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(reachable ? "Server connected" : "Server offline")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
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
        .card(radius: 20)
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
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.9)
                            .foregroundStyle(Theme.textTertiary)
                        Text(model.isEmpty ? "Not set" : model)
                            .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Change", action: onPick)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.04))
                )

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

struct ProfilesCard: View {
    let profiles: [LLMProfile]
    let activeProfile: String?
    let onActivate: (String) -> Void

    var body: some View {
        SectionCard(title: "Profiles", subtitle: "Switch models without editing keys.") {
            if profiles.isEmpty {
                Text("No saved profiles yet.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(profiles) { profile in
                        Button {
                            onActivate(profile.name)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: profile.name == activeProfile ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 15))
                                    .foregroundStyle(profile.name == activeProfile ? Theme.green : Theme.textTertiary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(profile.model ?? "default model")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(Theme.textTertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if profile.name == activeProfile {
                                    Text("ACTIVE")
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .tracking(0.7)
                                        .foregroundStyle(Theme.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Theme.green.opacity(0.1)))
                                }
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if profile.id != profiles.last?.id {
                            Divider().overlay(Theme.stroke)
                        }
                    }
                }
            }
        }
    }
}
