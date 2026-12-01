import AVFoundation

/// The installed system voices, read from `AVSpeechSynthesisVoice`. This is the
/// only file that touches the voice list, so sorting, filtering and fallback
/// stay testable in `VoiceCatalog`.
enum AppleVoiceCatalog {
    static func installed() -> [VoiceOption] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            VoiceOption(
                id: voice.identifier,
                name: voice.name,
                language: voice.language.replacingOccurrences(of: "_", with: "-"),
                quality: qualityName(voice.quality)
            )
        }
    }

    /// The voice to speak with. A saved identifier wins when it is installed.
    /// A removed voice falls back to the standard `en-US` voice. An unset
    /// preference keeps the old locale-based default, so nothing changes for
    /// users who never open the picker.
    static func voice(for preference: VoicePreference = VoicePreference()) -> AVSpeechSynthesisVoice? {
        switch VoiceCatalog.choice(savedIdentifier: preference.savedIdentifier, in: installed()) {
        case .selected(let option):
            return AVSpeechSynthesisVoice(identifier: option.id) ?? defaultVoice(VoiceOption.usEnglish)
        case .fallbackDefault:
            return defaultVoice(VoiceOption.usEnglish)
        case .unset:
            return defaultVoice(VoicePreference.defaultLanguage())
        }
    }

    static func defaultVoice(_ language: String = VoicePreference.defaultLanguage()) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: language)
            ?? AVSpeechSynthesisVoice(language: VoiceOption.usEnglish)
    }

    /// For the Settings preview: speak the chosen voice, else the default.
    static func previewVoice(identifier: String?) -> AVSpeechSynthesisVoice? {
        if let identifier, let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            return voice
        }
        return defaultVoice()
    }

    private static func qualityName(_ quality: AVSpeechSynthesisVoiceQuality) -> String {
        switch quality {
        case .enhanced: return "Enhanced"
        case .premium: return "Premium"
        default: return "Standard"
        }
    }
}
