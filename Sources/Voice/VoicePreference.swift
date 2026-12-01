import Foundation

/// Remembers which installed system voice to speak with. Only the identifier is
/// stored; the voice itself is looked up again on every launch so an iOS update
/// that renames or removes a voice cannot leave a stale choice behind.
struct VoicePreference {
    static let storageKey = "slawbot.voiceIdentifier"

    /// Storage is a tiny protocol so tests do not touch the real defaults.
    protocol Storage {
        func string(forKey key: String) -> String?
        func set(_ value: String?, forKey key: String)
    }

    struct UserDefaultsStorage: Storage {
        let defaults: UserDefaults

        init(defaults: UserDefaults = .standard) {
            self.defaults = defaults
        }

        func string(forKey key: String) -> String? {
            defaults.string(forKey: key)
        }

        func set(_ value: String?, forKey key: String) {
            if let value, !value.isEmpty {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }

    private let storage: any Storage

    init(storage: any Storage = UserDefaultsStorage()) {
        self.storage = storage
    }

    /// The saved identifier, or nil when the user never picked a voice.
    var savedIdentifier: String? {
        let value = storage.string(forKey: Self.storageKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty ?? true) ? nil : value
    }

    /// Saves a choice. A nil or empty identifier restores the app default.
    func save(_ identifier: String?) {
        storage.set(identifier?.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.storageKey)
    }

    /// The voice the speaker must use: the saved one when it is still installed,
    /// otherwise nil so AVFoundation applies the default `en-US` voice.
    func resolvedVoice(in voices: [VoiceOption]) -> VoiceOption? {
        VoiceCatalog.resolve(savedIdentifier: savedIdentifier, in: voices)
    }

    /// True when a saved voice exists but the device no longer reports it.
    /// The app then keeps speaking with the default and says nothing louder
    /// than a footnote in Settings.
    func savedVoiceIsMissing(in voices: [VoiceOption]) -> Bool {
        savedIdentifier != nil && resolvedVoice(in: voices) == nil
    }

    /// Language for the default voice. Follows the device language while it is
    /// English, so a UK region still ends up on the right accent.
    static func defaultLanguage(localeIdentifier: String? = nil) -> String {
        let raw = localeIdentifier ?? Locale.current.identifier
        let code = raw.replacingOccurrences(of: "_", with: "-")
        guard code.lowercased().hasPrefix("en") else { return VoiceOption.usEnglish }
        // "en-US-u-va-posix" is not a voice language; keep language and region.
        let parts = code.split(separator: "-")
        guard parts.count > 1 else { return VoiceOption.usEnglish }
        return "\(parts[0])-\(parts[1])"
    }
}
