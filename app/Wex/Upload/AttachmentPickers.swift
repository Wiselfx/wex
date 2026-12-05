import PhotosUI
import SwiftUI

/// Which picker to show.
enum AttachmentSource: Identifiable {
    case photos
    case files

    var id: Self { self }
}

/// Presents the photo library or the document picker and hands back the chosen items as
/// ``Attachment``s. Items that can't be used are reported as one message.
struct AttachmentPickers: ViewModifier {
    @Binding var source: AttachmentSource?
    let picked: ([Attachment]) -> Void
    let failed: (String) -> Void
    @State private var photos: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(
                isPresented: isPresented(.photos), selection: $photos,
                maxSelectionCount: AttachmentImporter.maxCount, matching: .images
            )
            .fileImporter(isPresented: isPresented(.files), allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case let .success(urls): importFiles(urls)
                case let .failure(error): failed(error.localizedDescription)
                }
            }
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                Task { await importPhotos(items) }
            }
    }

    private func isPresented(_ wanted: AttachmentSource) -> Binding<Bool> {
        Binding { source == wanted } set: { if !$0, source == wanted { source = nil } }
    }

    private func importFiles(_ urls: [URL]) {
        var attachments: [Attachment] = []
        var problems: [String] = []
        for url in urls.prefix(AttachmentImporter.maxCount) {
            do throws(AttachmentImporter.Failure) {
                attachments.append(try AttachmentImporter.file(url))
            } catch {
                problems.append(error.errorDescription ?? "")
            }
        }
        if urls.count > AttachmentImporter.maxCount { problems.append(AttachmentImporter.Failure.tooMany.errorDescription ?? "") }
        finish(attachments, problems)
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        var attachments: [Attachment] = []
        var problems: [String] = []
        for item in items {
            do throws(AttachmentImporter.Failure) {
                attachments.append(try await AttachmentImporter.photo(item))
            } catch {
                problems.append(error.errorDescription ?? "")
            }
        }
        finish(attachments, problems)
    }

    private func finish(_ attachments: [Attachment], _ problems: [String]) {
        if !attachments.isEmpty { picked(attachments) }
        if !problems.isEmpty { failed(problems.joined(separator: "\n")) }
    }
}

extension View {
    func attachmentPickers(
        source: Binding<AttachmentSource?>,
        picked: @escaping ([Attachment]) -> Void,
        failed: @escaping (String) -> Void
    ) -> some View {
        modifier(AttachmentPickers(source: source, picked: picked, failed: failed))
    }
}
