import Foundation

enum JSONCoding {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = JSONCoding.isoDate(raw) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unrecognized date: \(raw)"
            )
        }
        return decoder
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static func serverTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func isoDate(_ raw: Any?) -> Date? {
        if let number = raw as? NSNumber {
            return Date(timeIntervalSince1970: number.doubleValue > 10_000_000_000
                ? number.doubleValue / 1000
                : number.doubleValue)
        }
        guard var string = raw as? String else { return nil }
        string = string.replacingOccurrences(of: " ", with: "T")
        if let date = parsedISO(string) { return date }
        if !string.hasSuffix("Z"), string.range(of: #"[-+]\d{2}:?\d{2}$"#, options: .regularExpression) == nil {
            if let date = parsedISO(string + "Z") { return date }
        }
        return nil
    }

    /// Event ids are ULIDs. Their first 10 characters are the creation time,
    /// which stays ordered when the timestamp string does not parse.
    static func ulidDate(_ id: String) -> Date? {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        guard id.count >= 10 else { return nil }
        var millis: UInt64 = 0
        for character in id.prefix(10).uppercased() {
            guard let index = alphabet.firstIndex(of: character) else { return nil }
            millis = millis * 32 + UInt64(index)
        }
        return Date(timeIntervalSince1970: Double(millis) / 1000)
    }

    static func eventDate(_ raw: Any?, id: String) -> Date {
        isoDate(raw) ?? ulidDate(id) ?? Date()
    }

    private static func parsedISO(_ string: String) -> Date? {
        if let date = ISO8601DateFormatter.ohFractional.date(from: string)
            ?? ISO8601DateFormatter.ohPlain.date(from: string) {
            return date
        }
        guard let dot = string.firstIndex(of: ".") else { return nil }
        var end = string.index(after: dot)
        while end < string.endIndex, string[end].isNumber {
            end = string.index(after: end)
        }
        let digits = String(string[string.index(after: dot)..<end])
        guard !digits.isEmpty else { return nil }
        let millis = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        let normalized = String(string[..<string.index(after: dot)]) + millis + String(string[end...])
        return ISO8601DateFormatter.ohFractional.date(from: normalized)
            ?? ISO8601DateFormatter.ohPlain.date(from: String(string[..<dot]) + String(string[end...]))
    }
}

extension ISO8601DateFormatter {
    static let ohFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let ohPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
