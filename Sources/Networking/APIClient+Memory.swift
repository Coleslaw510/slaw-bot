import Foundation

struct MemoryDocument: Codable {
    let content: String
}

extension APIClient {
    func loadMemory() async throws -> MemoryDocument {
        try await get("memory")
    }

    func saveMemory(content: String) async throws -> MemoryDocument {
        try await send("PUT", "memory", json: ["content": content])
    }
}
