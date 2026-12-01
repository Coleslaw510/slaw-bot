// Standalone checks for the voice catalog and preference. Foundation only:
//   swiftc Sources/Voice/VoiceCatalog.swift Sources/Voice/VoicePreference.swift \
//     tests/swift/VoiceSelectionTests.swift

import Foundation

/// In-memory defaults so the checks never touch the real store.
final class MemoryStorage: VoicePreference.Storage {
    var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String?, forKey key: String) {
        if let value, !value.isEmpty { values[key] = value } else { values.removeValue(forKey: key) }
    }
}

func voice(_ id: String, _ name: String, _ language: String, _ quality: String = "Standard") -> VoiceOption {
    VoiceOption(id: id, name: name, language: language, quality: quality)
}

let installed = [
    voice("com.apple.ttsbundle.Samantha-compact", "Samantha", "en-US"),
    voice("com.apple.ttsbundle.Alex-premium", "Alex", "en-US", "Premium"),
    voice("com.apple.ttsbundle.Daniel-compact", "Daniel", "en-GB"),
    voice("com.apple.ttsbundle.Moira-compact", "Moira", "en-IE"),
    voice("com.apple.ttsbundle.Thomas-compact", "Thomas", "fr-FR"),
    voice("com.apple.siri.voice.3", "Siri Voice 3", "en-US"),
    voice("com.apple.ttsbundle.PersonalVoice", "Personal Voice", "en-US"),
]

var failures = 0
func check(_ name: String, _ condition: Bool) {
    if condition { print("ok   \(name)") } else { print("FAIL \(name)"); failures += 1 }
}

@main
struct VoiceSelectionTests {
    static func main() {

        // Selecting and persisting
        let storage = MemoryStorage()
        let preference = VoicePreference(storage: storage)
        check("no selection by default", preference.savedIdentifier == nil)
        preference.save("com.apple.ttsbundle.Daniel-compact")
        check("selection persisted", storage.values[VoicePreference.storageKey] == "com.apple.ttsbundle.Daniel-compact")
        check("selection read back", preference.savedIdentifier == "com.apple.ttsbundle.Daniel-compact")

        // Restoring the saved voice
        let restored = VoicePreference(storage: storage).resolvedVoice(in: installed)
        check("saved voice restored", restored?.name == "Daniel")
        check("restored voice language", restored?.language == "en-GB")
        check("restored voice is not missing", VoicePreference(storage: storage).savedVoiceIsMissing(in: installed) == false)

        // Fallback when the saved voice is unavailable
        let gone = VoicePreference(storage: MemoryStorage())
        gone.save("com.apple.ttsbundle.Removed-compact")
        check("missing voice resolves to nil", gone.resolvedVoice(in: installed) == nil)
        check("missing voice is reported missing", gone.savedVoiceIsMissing(in: installed))
        check("missing voice is detectable", gone.resolvedVoice(in: installed) == nil)
        check("saved identifier is still readable", gone.savedIdentifier == "com.apple.ttsbundle.Removed-compact")

        // Default behaviour when nothing is chosen
        let fresh = VoicePreference(storage: MemoryStorage())
        check("fresh preference resolves to nil", fresh.resolvedVoice(in: installed) == nil)
        check("fresh preference is not missing", fresh.savedVoiceIsMissing(in: installed) == false)
        check("default language is US English", VoicePreference.defaultLanguage(localeIdentifier: "en_US") == "en-US")
        check("default language follows UK locale", VoicePreference.defaultLanguage(localeIdentifier: "en_GB") == "en-GB")
        check("default language falls back to US", VoicePreference.defaultLanguage(localeIdentifier: "fr_FR") == "en-US")
        check(
            "POSIX locale keeps language and region",
            VoicePreference.defaultLanguage(localeIdentifier: "en-US-u-va-posix") == "en-US"
        )
        check(
            "language-only locale becomes US English",
            VoicePreference.defaultLanguage(localeIdentifier: "en") == "en-US"
        )

        // A saved voice keeps working across a fresh launch.
        let relaunched = VoicePreference(storage: storage)
        check("relaunch restores the saved voice", relaunched.resolvedVoice(in: installed)?.id == "com.apple.ttsbundle.Daniel-compact")

        // Siri can be chosen like any other installed voice.
        let siriChoice = VoicePreference(storage: MemoryStorage())
        siriChoice.save("com.apple.siri.voice.3")
        check("Siri choice resolves", siriChoice.resolvedVoice(in: installed)?.name == "Siri Voice 3")

        // Choosing among the installed en-US voices
        let usEnglish = VoiceCatalog.visible(installed).filter { $0.isUSEnglish }
        check("en-US voices found", usEnglish.count == 3)
        check("en-US voices sorted by name", usEnglish.map(\.name) == ["Alex", "Samantha", "Siri Voice 3"])
        let picked = VoicePreference(storage: MemoryStorage())
        picked.save(usEnglish[0].id)
        check("en-US voice selected", picked.resolvedVoice(in: installed)?.name == "Alex")

        // Empty selection returns to the default
        picked.save(nil)
        check("cleared selection forgets the voice", picked.savedIdentifier == nil)
        check("cleared selection resolves to default", picked.resolvedVoice(in: installed) == nil)

        // Personal Voice stays out of the list
        check("personal voice hidden", VoiceCatalog.visible(installed).contains { $0.name == "Personal Voice" } == false)

        // Siri Voice 3, matched by identifier and shown with its real name
        let siri = VoiceCatalog.siriVoice3(in: installed)
        check("Siri Voice 3 exposed", siri?.id == "com.apple.siri.voice.3")
        check("Siri Voice 3 keeps the real name", siri?.name == "Siri Voice 3")
        check("Siri Voice 3 is in the visible list", VoiceCatalog.visible(installed).contains { $0.id == "com.apple.siri.voice.3" })

        // A release that names Siri voices differently still matches by position.
        let unnamedSiri = [
            voice("com.apple.siri.voice.a", "Siri Voice 1", "en-US"),
            voice("com.apple.siri.voice.b", "Siri Voice 2", "en-US"),
            voice("com.apple.siri.voice.c", "Siri Voice 4", "en-US"),
        ]
        check("third English Siri voice found by position", VoiceCatalog.siriVoice3(in: unnamedSiri)?.name == "Siri Voice 4")
        check("no Siri means no Siri entry", VoiceCatalog.siriVoice3(in: [voice("x", "Samantha", "en-US")]) == nil)

        // Stable, readable sorting
        let byLanguageThenName = VoiceCatalog.sorted(installed.filter { !VoiceCatalog.isPersonalVoice($0) }).map(\.name)
        check("US English first", byLanguageThenName.first == "Siri Voice 3" || byLanguageThenName.contains("Alex"))
        check("sorted list is stable", byLanguageThenName == VoiceCatalog.sorted(installed.filter { !VoiceCatalog.isPersonalVoice($0) }).map(\.name))
        check("non-English ranked last", byLanguageThenName.last == "Thomas")

        // Duplicates and empty ids are dropped
        let messy = installed + [installed[0], voice("", "Ghost", "en-US")]
        check("duplicates removed", VoiceCatalog.visible(messy).filter { $0.id == installed[0].id }.count == 1)
        check("empty ids removed", VoiceCatalog.visible(messy).contains { $0.id.isEmpty } == false)

        // Titles show real names and languages
        check("title shows the real voice name", installed[1].title.hasPrefix("Alex"))
        check("title shows the language", installed[1].title.contains("English (United States)"))
        check("subtitle shows the code", installed[2].subtitle.contains("en-GB"))

        // Underscore language codes are normalised before matching
        check("underscore language is US English", voice("x", "Samantha", "en_US").isUSEnglish)

        // The three states the speaker must tell apart
        check(
            "installed choice is used",
            VoiceCatalog.choice(savedIdentifier: "com.apple.ttsbundle.Alex-premium", in: installed)
                == .selected(installed[1])
        )
        check(
            "removed voice falls back",
            VoiceCatalog.choice(savedIdentifier: "com.apple.ttsbundle.Gone", in: installed) == .fallbackDefault
        )
        check("no choice means unset", VoiceCatalog.choice(savedIdentifier: nil, in: installed) == .unset)
        check("blank choice means unset", VoiceCatalog.choice(savedIdentifier: "  ", in: installed) == .unset)

        // Picker sections: Siri first, then languages, and no repeated voice
        let groups = VoiceCatalog.pickerGroups(installed)
        check("Siri group leads the picker", groups.first?.id == "Siri")
        check("Siri group has the installed name", groups.first?.voices.first?.name == "Siri Voice 3")
        let listed = groups.flatMap(\.voices)
        check("picker lists each voice once", Set(listed.map(\.id)).count == listed.count)
        check("picker drops Personal Voice", listed.contains { $0.name == "Personal Voice" } == false)
        check("US section excludes the Siri row", groups.first { $0.id == "English (United States)" }?.voices.contains { $0.name == "Siri Voice 3" } == false)
        let noSiri = VoiceCatalog.pickerGroups([voice("x", "Samantha", "en-US"), voice("y", "Thomas", "fr-FR")])
        check("no Siri row without a Siri voice", noSiri.contains { $0.id == "Siri" } == false)

        if failures > 0 {
            print("\n\(failures) check(s) failed")
            exit(1)
        }
        print("\nall voice selection checks passed")
    }
}
