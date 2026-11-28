import Foundation

extension AppStore {
    @discardableResult
    func loadSecrets() async -> String? {
        guard let client else { return "Set a valid server address in Settings." }
        do {
            secrets = try await client.secrets()
            return nil
        } catch {
            lastError = error.localizedDescription
            return error.localizedDescription
        }
    }

    func createSecret(name: String, value: String, description: String) async throws {
        guard let client else { throw APIError.badURL }
        try await client.createSecret(name: name, value: value, description: description)
        await loadSecrets()
    }

    func deleteSecret(_ secret: SecretItem) async throws {
        guard let client else { throw APIError.badURL }
        try await client.deleteSecret(name: secret.name)
        secrets.removeAll { $0.name == secret.name }
    }
}
