import SwiftUI

struct ProfilesCard: View {
    let profiles: [LLMProfile]
    let activeProfile: String?
    let onActivate: (String) -> Void
    let onAdd: () -> Void
    let onEdit: (LLMProfile) -> Void
    let onDelete: (String) -> Void

    var body: some View {
        SectionCard(
            title: "LLM profiles",
            subtitle: "A model, key and base URL you can give each conversation."
        ) {
            VStack(spacing: 0) {
                if profiles.isEmpty {
                    Text("No profiles yet. Add one to choose a model per conversation.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 10)
                } else {
                    ForEach(profiles) { profile in
                        row(profile)
                        if profile.id != profiles.last?.id {
                            Divider().overlay(Theme.stroke)
                        }
                    }
                }

                Button(action: onAdd) {
                    HStack(spacing: 7) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                        Text("New profile")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .glassRounded(14)
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 10)
            }
        }
    }

    private func row(_ profile: LLMProfile) -> some View {
        let active = profile.name == activeProfile
        return HStack(spacing: 10) {
            Button {
                if !active { onActivate(profile.name) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(active ? Theme.textPrimary : Theme.textTertiary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text(profile.model ?? "default model")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if profile.apiKeySet == true {
                        Image(systemName: "key")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if active {
                        Text("Active")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .glassCapsule()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    onEdit(profile)
                } label: {
                    Label("Edit profile", systemImage: "slider.horizontal.3")
                }
                if !active {
                    Button {
                        onActivate(profile.name)
                    } label: {
                        Label("Make active", systemImage: "checkmark")
                    }
                }
                Button(role: .destructive) {
                    onDelete(profile.name)
                } label: {
                    Label("Delete profile", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 9)
    }
}
