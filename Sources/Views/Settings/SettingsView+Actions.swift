import SwiftUI

/// Loading and the button actions. Split from `SettingsView` so both files stay
/// short; the helpers are only used by the settings screen.
extension SettingsView {
    func load() async {
        if !didLoad {
            didLoad = true
            serverDraft = store.serverURL
            tokenDraft = store.accessToken
            runtimeDraft = store.runtimeOverride
        }
        await store.loadSettings()
        await store.loadMemory()
        memoryDraft = store.memoryContent
        _ = await store.loadSecrets()
        syncModel(force: false)
    }

    func saveConnection() {
        isSavingConnection = true
        status = nil
        Task {
            await store.applyConnection(
                serverURL: serverDraft,
                token: tokenDraft,
                runtimeOverride: runtimeDraft
            )
            statusIsSuccess = store.isReachable
            status = store.isReachable ? "Connected to \(host)." : (store.lastError ?? "Could not reach the server.")
            isSavingConnection = false
            syncModel(force: true)
        }
    }

    func testRuntime() {
        status = nil
        Task {
            let result = await store.testRuntime()
            status = result
            statusIsSuccess = result.localizedCaseInsensitiveContains("reachable")
        }
    }

    func reset() {
        serverDraft = AppStore.defaultServerURL
        tokenDraft = ""
        runtimeDraft = ""
        saveConnection()
    }

    func saveMemory() {
        isSavingMemory = true
        status = nil
        Task {
            do {
                try await store.saveMemory(memoryDraft)
                statusIsSuccess = true
                status = "Memory saved."
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
            isSavingMemory = false
        }
    }
    func saveModel() {
        isSavingModel = true
        status = nil
        Task {
            do {
                try await store.saveLLM(
                    model: modelDraft,
                    apiKey: apiKeyDraft,
                    baseURL: baseURLDraft
                )
                apiKeyDraft = ""
                statusIsSuccess = true
                status = "Model settings saved."
                syncModel(force: true)
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
            isSavingModel = false
        }
    }

    func activate(_ name: String) {
        status = nil
        Task {
            do {
                try await store.activateProfile(name)
                statusIsSuccess = true
                status = "Activated \(name)."
                syncModel(force: true)
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
        }
    }

    func deleteProfile(_ name: String) {
        status = nil
        Task {
            do {
                try await store.deleteProfile(named: name)
                statusIsSuccess = true
                status = "Deleted \(name)."
            } catch {
                statusIsSuccess = false
                status = error.localizedDescription
            }
        }
    }

    func syncModel(force: Bool) {
        guard force || modelDraft.isEmpty else { return }
        modelDraft = store.settings?.activeModel
            ?? store.profile(named: store.activeProfile)?.model
            ?? ""
        if force || baseURLDraft.isEmpty {
            let profileBase = store.profile(named: store.activeProfile)?.baseUrl
            baseURLDraft = store.settings?.activeBaseURL ?? profileBase ?? ""
        }
    }
}
