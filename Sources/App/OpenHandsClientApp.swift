import SwiftUI

@main
@MainActor
struct OpenHandsClientApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ConversationListView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
