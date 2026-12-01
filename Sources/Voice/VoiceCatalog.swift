import Foundation

/// One installed speech voice, reduced to the fields the picker needs. Kept
/// free of AVFoundation so sorting, Siri matching and fallback rules can be
/// tested on any platform.
struct VoiceOption: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    /// BCP-47 code such as "en-US". Underscores are normalised away.
    let language: String
    var quality: String = "Default"

    static let usEnglish = "en-US"

    var isEnglish: Bool { normalisedLanguage.hasPrefix("en") }
    var isUSEnglish: Bool { normalisedLanguage == "en-us" }

    /// Apple returns "en_US"; the picker and the tests use "en-US".
    var normalisedLanguage: String {
        language.replacingOccurrences(of: "_", with: "-").lowercased()
    }
    var regionName: String { VoiceCatalog.languageName(for: language) }

    /// "Samantha · English (United States)" — the actual installed name first,
    /// never a generic label.
    var title: String { "\(name) · \(regionName)" }
    var subtitle: String { "\(language) · \(quality)" }
}

enum VoiceCatalog {
    static let fallbackLanguage = VoiceOption.usEnglish

    /// Apple exposes Personal Voice only when it is installed. If it ever
    /// appears, it is excluded: cloning a voice is not this app's job.
    static func isPersonalVoice(_ voice: VoiceOption) -> Bool {
        let haystack = (voice.id + " " + voice.name).lowercased()
        return haystack.contains("personalvoice") || haystack.contains("personal voice")
    }

    static func isSiri(_ voice: VoiceOption) -> Bool {
        (voice.id + " " + voice.name).lowercased().contains("siri")
    }

    /// Siri voice numbers vary by iOS release. Match a number in the identifier
    /// or the name; never rely on one exact spelling.
    static func isSiriVoice3(_ voice: VoiceOption) -> Bool {
        guard isSiri(voice) else { return false }
        let haystack = (voice.id + " " + voice.name).lowercased()
        let markers = ["voice 3", "voice3", "voice-3", "voice_3", "(3)", "_3", "-3"]
        return markers.contains { haystack.contains($0) }
    }

    /// The installed Siri Voice 3, or the third English Siri voice when the
    /// release does not number them. Returns nil when no Siri voice is
    /// installed, so the picker simply shows what the device has.
    static func siriVoice3(in voices: [VoiceOption]) -> VoiceOption? {
        let siri = sorted(voices.filter { isSiri($0) && $0.isEnglish })
        if let numbered = siri.first(where: isSiriVoice3) { return numbered }
        return siri.indices.contains(2) ? siri[2] : nil
    }

    /// Everything the picker may show: no Personal Voice, no duplicate ids.
    static func visible(_ voices: [VoiceOption]) -> [VoiceOption] {
        var seen = Set<String>()
        var result: [VoiceOption] = []
        for voice in voices {
            guard !voice.id.isEmpty, !isPersonalVoice(voice) else { continue }
            guard seen.insert(voice.id).inserted else { continue }
            result.append(voice)
        }
        return sorted(result)
    }

    /// English first, US English above the rest, then by language and name so
    /// the list never reshuffles between launches.
    static func sorted(_ voices: [VoiceOption]) -> [VoiceOption] {
        voices.sorted { lhs, rhs in
            let left = rank(lhs)
            let right = rank(rhs)
            if left != right { return left < right }
            let language = lhs.language.compare(rhs.language, options: .caseInsensitive)
            if language != .orderedSame { return language == .orderedAscending }
            let name = lhs.name.compare(
                rhs.name,
                options: [.caseInsensitive, .diacriticInsensitive]
            )
            if name != .orderedSame { return name == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    private static func rank(_ voice: VoiceOption) -> Int {
        if voice.isUSEnglish { return 0 }
        if voice.isEnglish { return 1 }
        return 2
    }

    /// The installed voice for a saved identifier, or nil for "app default".
    /// A saved voice that is gone falls back without an error.
    static func resolve(savedIdentifier: String?, in voices: [VoiceOption]) -> VoiceOption? {
        let wanted = (savedIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        return voices.first { $0.id == wanted }
    }

    /// One heading in the picker. `id` is also the visible title.
    struct VoiceGroup: Identifiable, Equatable {
        let id: String
        let voices: [VoiceOption]
    }

    /// The picker's sections. An installed Siri Voice 3 leads the list so it is
    /// easy to find, then US English, the rest of English, and other languages.
    /// A voice appears once: the Siri row is removed from its language group.
    static func pickerGroups(_ voices: [VoiceOption]) -> [VoiceGroup] {
        var rest = visible(voices)
        var groups: [VoiceGroup] = []
        if let siri = siriVoice3(in: rest) {
            groups.append(VoiceGroup(id: "Siri", voices: [siri]))
            rest.removeAll { $0.id == siri.id }
        }
        let englishUS = rest.filter { $0.isUSEnglish }
        let englishOther = rest.filter { $0.isEnglish && !$0.isUSEnglish }
        let other = rest.filter { !$0.isEnglish }
        for (title, group) in [
            ("English (United States)", englishUS),
            ("Other English", englishOther),
            ("Other languages", other)
        ] where !group.isEmpty {
            groups.append(VoiceGroup(id: title, voices: group))
        }
        return groups
    }

    /// What the speaker must do for a stored preference. Keeping this a value
    /// makes the three cases — chosen, missing, never chosen — testable without
    /// AVFoundation.
    enum VoiceChoice: Equatable {
        /// The user's voice is still installed.
        case selected(VoiceOption)
        /// A voice was saved but the device no longer reports it.
        case fallbackDefault
        /// The user never picked a voice, so the old locale-based default stays.
        case unset
    }

    static func choice(savedIdentifier: String?, in voices: [VoiceOption]) -> VoiceChoice {
        if let voice = resolve(savedIdentifier: savedIdentifier, in: voices) {
            return .selected(voice)
        }
        let saved = (savedIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? .unset : .fallbackDefault
    }

    static func languageName(for code: String) -> String {
        switch code.replacingOccurrences(of: "_", with: "-").lowercased() {
        case "en-us": return "English (United States)"
        case "en-gb": return "English (United Kingdom)"
        case "en-au": return "English (Australia)"
        case "en-ca": return "English (Canada)"
        case "en-ie": return "English (Ireland)"
        case "en-in": return "English (India)"
        case "en-nz": return "English (New Zealand)"
        case "en-za": return "English (South Africa)"
        case "es-es": return "Spanish (Spain)"
        case "es-mx": return "Spanish (Mexico)"
        case "fr-fr": return "French (France)"
        case "fr-ca": return "French (Canada)"
        case "de-de": return "German (Germany)"
        case "it-it": return "Italian (Italy)"
        case "pt-br": return "Portuguese (Brazil)"
        case "pt-pt": return "Portuguese (Portugal)"
        case "ja-jp": return "Japanese (Japan)"
        case "ko-kr": return "Korean (Korea)"
        case "zh-cn": return "Chinese (Mandarin, China)"
        case "zh-tw": return "Chinese (Mandarin, Taiwan)"
        case "hi-in": return "Hindi (India)"
        case "nl-nl": return "Dutch (Netherlands)"
        case "pl-pl": return "Polish (Poland)"
        case "ru-ru": return "Russian (Russia)"
        case "sv-se": return "Swedish (Sweden)"
        case "tr-tr": return "Turkish (Turkey)"
        default: return code.uppercased()
        }
    }
}
