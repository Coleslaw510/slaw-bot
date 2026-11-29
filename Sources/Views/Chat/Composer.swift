import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct Composer: View {
    @Binding var text: String
    @Binding var attachments: [PendingAttachment]
    let isEnabled: Bool
    let isSending: Bool
    let placeholder: String
    var onError: (String) -> Void = { _ in }
    let onSend: () -> Void

    @FocusState private var focused: Bool
    @State private var showSources = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItems: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty { attachmentStrip }
            HStack(alignment: .bottom, spacing: 10) {
                attachButton
                field
                sendButton
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [Theme.backgroundBottom.opacity(0.6), Theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .confirmationDialog("Attach", isPresented: $showSources, titleVisibility: .visible) {
            Button("Photo library") { showPhotos = true }
            Button("File") { showFiles = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 4, matching: .images)
        .fileImporter(
            isPresented: $showFiles,
            allowedContentTypes: [.image, .pdf, .text, .plainText, .json, .data],
            allowsMultipleSelection: true
        ) { result in
            loadFiles(result)
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPhotos(items) }
        }
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { attachment in
                    chip(attachment)
                }
            }
        }
    }

    private func chip(_ attachment: PendingAttachment) -> some View {
        HStack(spacing: 6) {
            if attachment.isImage, let image = UIImage(data: attachment.data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: "doc.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(attachment.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text(attachment.byteCount)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(Theme.textPrimary)
            Button {
                attachments.removeAll { $0.id == attachment.id }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.fieldFill)
        )
    }

    private var attachButton: some View {
        Button { showSources = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isEnabled ? Theme.accent : Theme.textTertiary)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Theme.iconFill))
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled || isSending)
        .accessibilityLabel("Attach a photo or file")
    }

    private var field: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .font(.system(size: 15.5))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1...6)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.fieldFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            )
            .focused($focused)
            .disabled(!isEnabled)
    }

    private var sendButton: some View {
        Button(action: sendIfPossible) {
            ZStack {
                Circle().fill(canSend ? Theme.accent : Theme.iconFill)
                if isSending {
                    ProgressView().tint(Theme.backgroundTop).scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSend ? Theme.backgroundTop : Theme.textTertiary)
                }
            }
            .frame(width: 42, height: 42)
        }
        .buttonStyle(PressableStyle())
        .disabled(!canSend)
        .accessibilityLabel("Send")
    }

    private var canSend: Bool {
        isEnabled && !isSending && (!text.trimmed.isEmpty || !attachments.isEmpty)
    }

    private func sendIfPossible() {
        guard canSend else { return }
        focused = false
        onSend()
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        var next: [PendingAttachment] = []
        for (index, item) in items.enumerated() {
            if let data = try? await item.loadTransferable(type: Data.self),
               let photo = AttachmentPrep.photo(data, index: attachments.count + index) {
                next.append(photo)
            }
        }
        photoItems = []
        add(next)
    }

    private func loadFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            onError(error.localizedDescription)
        case .success(let urls):
            var next: [PendingAttachment] = []
            for url in urls {
                switch AttachmentPrep.file(at: url) {
                case .success(let attachment):
                    next.append(attachment)
                case .failure(let error):
                    onError(error.message)
                }
            }
            add(next)
        }
    }

    private func add(_ next: [PendingAttachment]) {
        guard !next.isEmpty else { return }
        if attachments.count + next.count > 6 {
            onError("Attach up to 6 files at a time.")
            let room = max(0, 6 - attachments.count)
            attachments.append(contentsOf: next.prefix(room))
            return
        }
        attachments.append(contentsOf: next)
    }
}
