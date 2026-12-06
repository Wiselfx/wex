import SwiftUI

/// A text box over the bottom of the terminal for writing input with the system's text
/// tools: autocorrect, dictation, selection, paste. Photos and files can be attached; they
/// upload at once, and Send adds their server paths after the text. Send pastes into the
/// terminal (bracketed when the program asks for it) and presses Return. The draft stays
/// with the session while the box is closed.
struct ComposerBar: View {
    @Bindable var session: TerminalSession
    @FocusState private var focused: Bool
    @State private var source: AttachmentSource?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !session.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(session.attachments) { attachment in
                            AttachmentChip(attachment: attachment) {
                                withAnimation(Motion.fading(Motion.list)) { session.removeAttachment(attachment.id) }
                            }
                            .transition(.moving(.scale.combined(with: .opacity)))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
                }
                .scrollIndicators(.hidden)
            }
            HStack(alignment: .bottom, spacing: 8) {
                Button("Close Composer", systemImage: "xmark") { session.isComposing = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(width: 36, height: 36)
                Menu("Attach", systemImage: "paperclip") {
                    Button("Photo Library", systemImage: "photo.on.rectangle") { source = .photos }
                    Button("Files", systemImage: "folder") { source = .files }
                    if UIPasteboard.general.hasImages {
                        Button("Paste Image", systemImage: "doc.on.clipboard", action: pasteImage)
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 36, height: 36)
                TextField("Input", text: $session.draft, axis: .vertical)
                    .lineLimit(1...8)
                    .focused($focused)
                    .textInputAutocapitalization(.sentences)
                    .padding(.vertical, 8)
                    .submitLabel(.return)
                // Pressed while uploads run, Send waits for them; pressed again, it calls the
                // send off.
                Button(
                    session.sendsWhenUploaded ? "Cancel Sending" : "Send",
                    systemImage: session.sendsWhenUploaded ? "stop.circle.fill" : "arrow.up.circle.fill"
                ) {
                    if session.sendsWhenUploaded { session.cancelSending() } else { send() }
                }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .contentTransition(.symbolEffect(.replace))
                    .buttonStyle(.borderless)
                    .frame(width: 36, height: 36)
                    .disabled(!session.hasDraft)
                    .overlay {
                        // Uploads still running: the share of their bytes sent, around Send.
                        if let progress = uploadProgress {
                            Circle()
                                .trim(from: 0, to: progress)
                                .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 30, height: 30)
                                .animation(Motion.fading(.linear(duration: 0.2)), value: progress)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityValue(uploadProgress.map { Text("Uploading, \($0.formatted(.percent.precision(.fractionLength(0))))") } ?? Text(""))
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .animation(Motion.fading(Motion.list), value: session.attachments.map(\.id))
        .onAppear { focused = true }
        .sensoryFeedback(.impact(weight: .light), trigger: session.sentDrafts)
        .attachmentPickers(source: $source) { session.attach($0) } failed: { session.uploadError = $0 }
    }

    /// Bytes uploaded over bytes to upload, while any attachment is still on its way.
    private var uploadProgress: Double? {
        let pending = session.attachments.filter { attachment in
            switch attachment.state {
            case .waiting, .uploading: true
            case .uploaded, .failed: false
            }
        }
        guard !pending.isEmpty else { return nil }
        let total = session.attachments.reduce(0.0) { $0 + Double($1.size) }
        guard total > 0 else { return 0 }
        let sent = session.attachments.reduce(0.0) { sum, attachment in
            switch attachment.state {
            case let .uploading(fraction): sum + fraction * Double(attachment.size)
            case .uploaded: sum + Double(attachment.size)
            case .waiting, .failed: sum
            }
        }
        return sent / total
    }

    private func send() {
        session.sendDraft()
        focused = true
    }

    private func pasteImage() {
        guard let image = UIPasteboard.general.image else { return }
        do throws(AttachmentImporter.Failure) {
            session.attach([try AttachmentImporter.image(image)])
        } catch {
            session.uploadError = error.errorDescription
        }
    }
}
