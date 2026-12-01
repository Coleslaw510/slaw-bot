import SwiftUI
import AVFoundation

/// Settings card for the spoken-reply voice. It lists the voices iOS actually
/// installs, saves only the identifier, and can preview the choice.
@MainActor
struct VoiceSettingsCard: View {
    @State private var voices: [VoiceOption] = []
    @State private var saved: String?
    @State private var showPicker = false
    @State private var previewer: AppleSpeechSpeaker?

    private let preference = VoicePreference()

    var body: some View {
        SectionCard(title: "Voice", subtitle: "The Apple voice that reads Slaw's replies.") {
            VStack(spacing: 12) {
                Button {
                    showPicker = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(currentTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text(currentSubtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .glassField(radius: 14)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Voice")
                .accessibilityValue(currentTitle)
                .accessibilityHint("Choose the voice that reads replies")

                HStack(spacing: 10) {
                    SettingsActionButton(
                        title: "Preview",
                        systemImage: "play.circle",
                        action: preview
                    )
                    if saved != nil || selectedVoice != nil {
                        SettingsActionButton(
                            title: "Use default",
                            systemImage: "arrow.counterclockwise",
                            action: useDefault
                        )
                    }
                }

                if let note {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .onAppear(perform: load)
        .sheet(isPresented: $showPicker) {
            VoicePickerView(voices: voices, selected: $saved) { identifier in
                preference.save(identifier)
                previewer?.stop()
            }
        }
    }

    private var selectedVoice: VoiceOption? {
        VoiceCatalog.resolve(savedIdentifier: saved, in: voices)
    }

    private var currentTitle: String {
        selectedVoice?.title ?? "System default"
    }

    private var currentSubtitle: String {
        if let voice = selectedVoice { return voice.subtitle }
        return VoicePreference.defaultLanguage() + " · Default voice"
    }

    /// Explains a saved voice that an iOS update removed. The app keeps talking
    /// with the default rather than going silent.
    private var note: String? {
        guard saved != nil, selectedVoice == nil else { return nil }
        return "The saved voice is no longer installed. Slaw uses the default voice."
    }

    private func load() {
        voices = VoiceCatalog.visible(AppleVoiceCatalog.installed())
        saved = preference.savedIdentifier
    }

    private func preview() {
        let speaker = previewer ?? AppleSpeechSpeaker()
        previewer = speaker
        speaker.speak(
            "Hi, I'm Slaw. This is how I will sound on your calls.",
            voice: AppleVoiceCatalog.previewVoice(identifier: selectedVoice?.id)
        )
    }

    private func useDefault() {
        preference.save(nil)
        saved = nil
        previewer?.stop()
    }
}
