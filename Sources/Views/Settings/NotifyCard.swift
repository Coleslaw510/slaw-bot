import SwiftUI
import UIKit

struct NotifyCard: View {
    @ObservedObject var notify: NotifyStore
    @State private var status: String?
    @State private var statusIsSuccess = false
    @State private var copied = false

    var body: some View {
        SectionCard(title: "Notifications", subtitle: "A push from the ntfy app when a task ends.") {
            VStack(spacing: 13) {
                NotifyToggleRow(
                    title: "Enabled",
                    detail: "Send a notification when a task finishes or fails.",
                    isOn: $notify.settings.enabled
                )

                SettingsField(
                    label: "NTFY SERVER",
                    placeholder: NotifySettings.defaultServer,
                    text: $notify.settings.server,
                    keyboard: .URL,
                    footer: "Leave as ntfy.sh, or use your own server. A full topic link is split automatically."
                )

                HStack(alignment: .bottom, spacing: 8) {
                    SettingsField(
                        label: "TOPIC",
                        placeholder: "slawbot-xxxxxxxx",
                        text: $notify.settings.topic,
                        footer: "Subscribe to this exact name in the ntfy app."
                    )
                    Button {
                        notify.settings.topic = NotifySettings.makeTopic()
                        copied = false
                    } label: {
                        Text("Generate")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(Theme.accent.opacity(0.12))
                            )
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.bottom, 18)
                }

                if !effectiveTopic.isEmpty && !notify.settings.topicIsValid {
                    Text("Use 1-64 letters, numbers, dashes or underscores.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !effectiveTopic.isEmpty {
                    Button {
                        UIPasteboard.general.string = effectiveTopic
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy \(effectiveTopic)", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(copied ? Theme.green : Theme.accent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                SettingsField(
                    label: "ACCESS TOKEN",
                    placeholder: "Optional, for protected topics",
                    text: $notify.token,
                    secure: true,
                    footer: "Only needed when the topic requires authentication."
                )

                VStack(spacing: 10) {
                    NotifyToggleRow(title: "When a task finishes", detail: nil, isOn: $notify.settings.notifyFinished)
                    NotifyToggleRow(title: "When a task fails", detail: nil, isOn: $notify.settings.notifyFailed)
                    NotifyToggleRow(
                        title: "Show conversation title",
                        detail: "Turn off if the lock screen should not show what you were working on.",
                        isOn: $notify.settings.showTitle
                    )
                }

                SettingsActionButton(
                    title: "Send test notification",
                    systemImage: "paperplane.fill",
                    prominent: true,
                    isLoading: notify.isSendingTest,
                    action: test
                )

                if let status {
                    SettingsStatusLine(message: status, success: statusIsSuccess)
                }

                Text("Install ntfy on the phone, tap +, and subscribe to this topic on this server. The app notifies while it is running; for a locked phone use tools/ntfy_watch.py.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var effectiveTopic: String { notify.settings.resolved.topic }

    private func test() {
        status = nil
        Task {
            let result = await notify.sendTest()
            status = result
            statusIsSuccess = result.localizedCaseInsensitiveContains("sent")
        }
    }
}

struct NotifyToggleRow: View {
    let title: String
    let detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                Capsule()
                    .fill(isOn ? Theme.green : Theme.trackFill)
                    .frame(width: 42, height: 26)
                    .overlay(
                        Circle()
                            .fill(Theme.backgroundTop)
                            .frame(width: 20, height: 20)
                            .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                            .offset(x: isOn ? 8 : -8)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: isOn)
    }
}
