import SwiftUI

struct ToolRowView: View {
    let item: ToolItem

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(item.failed ? Theme.red : Theme.accent)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(
                        (item.failed ? Theme.red : Theme.accent).opacity(0.12)
                    ))

                Text(item.title.isEmpty ? displayName : item.title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let exitCode = item.exitCode {
                    Text("exit \(exitCode)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(exitCode == 0 ? Theme.green : Theme.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(
                            (exitCode == 0 ? Theme.green : Theme.red).opacity(0.1)
                        ))
                }

                Image(systemName: item.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(item.failed ? Theme.red : Theme.green.opacity(0.8))
            }

            if !item.detail.isEmpty {
                Text(item.detail)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(expanded ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !item.output.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    if !item.detail.isEmpty {
                        Divider().overlay(Theme.stroke)
                    }
                    Text(item.output)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(item.failed ? Theme.red.opacity(0.9) : Theme.textSecondary)
                        .lineLimit(expanded ? nil : 4)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if isLong {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                } label: {
                    Text(expanded ? "Show less" : "Show more")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(item.failed ? Theme.red.opacity(0.25) : Theme.stroke, lineWidth: 1)
                )
        )
        .padding(.leading, 35)
    }

    private var isLong: Bool {
        item.detail.count > 150 || item.output.count > 260
    }

    private var displayName: String {
        let kind = item.kind.lowercased()
        if kind.contains("bash") || kind.contains("terminal") { return "Terminal" }
        if kind.contains("fileeditor") || kind.contains("strreplace") { return "File edit" }
        if kind.contains("browser") { return "Browser" }
        if kind.contains("tasktracker") { return "Task list" }
        if kind.contains("finish") { return "Finished" }
        if kind.contains("think") { return "Thinking" }
        if kind.contains("switchllm") { return "Model switch" }
        if kind.contains("planning") { return "Plan" }

        let raw = item.toolName
        guard !raw.isEmpty else { return "Tool" }
        return raw.unicodeScalars.reduce(into: "") { result, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar), !result.isEmpty {
                result.append(" ")
            }
            result.append(String(scalar))
        }
    }

    private var iconName: String {
        let kind = item.kind.lowercased()
        if kind.contains("bash") || kind.contains("terminal") { return "terminal" }
        if kind.contains("fileeditor") || kind.contains("strreplace") { return "pencil.line" }
        if kind.contains("browser") { return "globe" }
        if kind.contains("tasktracker") { return "checklist" }
        if kind.contains("finish") { return "flag.checkered" }
        if kind.contains("think") { return "brain" }
        if kind.contains("switchllm") { return "arrow.triangle.2.circlepath" }
        return item.isObservation ? "doc.text.magnifyingglass" : "wrench.and.screwdriver"
    }
}
