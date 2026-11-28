import SwiftUI

struct AboutCard: View {
    let serverHost: String

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        SectionCard(title: "About") {
            VStack(spacing: 10) {
                SettingsInfoRow(label: "App", value: "Slaw Bot \(version)")
                SettingsInfoRow(label: "Server", value: serverHost)
                Divider().overlay(Theme.stroke)
                Link(destination: URL(string: "https://docs.openhands.dev/")!) {
                    HStack(spacing: 8) {
                        Image(systemName: "book.closed")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text("OpenHands documentation")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
        }
    }
}
