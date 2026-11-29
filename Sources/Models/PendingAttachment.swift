import Foundation

struct PendingAttachment: Identifiable, Equatable {
    let id: UUID
    var name: String
    var mime: String
    var data: Data
    var isImage: Bool

    var byteCount: String {
        let kb = Double(data.count) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        return String(format: "%.1f MB", kb / 1024)
    }
}
