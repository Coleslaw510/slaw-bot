import SwiftUI

/// Grouped picker for installed voices. English comes first, US English at the
/// top, and every row shows the real installed name and its language.
struct VoicePickerView: View {
    let voices: [VoiceOption]
    @Binding var selected: String?
    var onChange: (String?) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    private var groups: [VoiceCatalog.VoiceGroup] {
        VoiceCatalog.pickerGroups(voices)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                List {
                    Section {
                        row(for: nil, title: "System default", subtitle: "Follows the device language")
                    }
                    ForEach(groups) { group in
                        SwiftUI.Section(group.id) {
                            ForEach(group.voices) { voice in
                                row(for: voice.id, title: voice.title, subtitle: voice.subtitle)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func row(for identifier: String?, title: String, subtitle: String) -> some View {
        Button {
            selected = identifier
            onChange(identifier)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                if selected == identifier {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(selected == identifier ? [.isButton, .isSelected] : .isButton)
    }
}
