import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Turns photos, files and pasted images into ``Attachment``s. Photos in formats other
/// programs rarely read (HEIC) become JPEG; others keep their original bytes.
enum AttachmentImporter {
    enum Failure: LocalizedError, Equatable {
        case tooLarge(String)
        case unreadable(String)
        case tooMany

        var errorDescription: String? {
            switch self {
            case let .tooLarge(name): String(localized: "\(name) is larger than 1 GB.")
            case let .unreadable(name): String(localized: "\(name) can't be read.")
            case .tooMany: String(localized: "At most \(AttachmentImporter.maxCount) files at a time.")
            }
        }
    }

    static let maxCount = 10
    /// The server's limit.
    static let maxSize: UInt64 = 1024 * 1024 * 1024
    private static let thumbnailSize = CGSize(width: 120, height: 120)

    static func photo(_ item: PhotosPickerItem) async throws(Failure) -> Attachment {
        let type = item.supportedContentTypes.first ?? .jpeg
        let name = "photo-\(stamp())"
        guard let data = try? await item.loadTransferable(type: Data.self) else { throw .unreadable(name) }
        let keeps = [UTType.jpeg, .png, .gif, .webP].contains { type.conforms(to: $0) }
        if keeps {
            return try save(data, name: "\(name).\(type.preferredFilenameExtension ?? "jpg")", kind: .image)
        }
        guard let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.9) else { throw .unreadable(name) }
        return try save(jpeg, name: "\(name).jpg", kind: .image)
    }

    static func image(_ image: UIImage) throws(Failure) -> Attachment {
        let name = "pasted-\(stamp()).png"
        guard let png = image.pngData() else { throw .unreadable(name) }
        return try save(png, name: name, kind: .image)
    }

    /// A file from the document picker (security-scoped).
    static func file(_ url: URL) throws(Failure) -> Attachment {
        let name = url.lastPathComponent
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = try folder()
        let copy = folder.appending(path: name)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            throw .unreadable(name)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: copy.path)[.size] as? UInt64) ?? 0
        guard size <= maxSize else {
            try? FileManager.default.removeItem(at: folder)
            throw .tooLarge(name)
        }
        let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
        return Attachment(
            kind: isImage ? .image : .file, name: name, file: copy, size: size,
            thumbnail: isImage ? UIImage(contentsOfFile: copy.path)?.preparingThumbnail(of: thumbnailSize) : nil
        )
    }

    private static func save(_ data: Data, name: String, kind: Attachment.Kind) throws(Failure) -> Attachment {
        guard UInt64(data.count) <= maxSize else { throw .tooLarge(name) }
        let file = try folder().appending(path: name)
        do {
            try data.write(to: file, options: .completeFileProtection)
        } catch {
            throw .unreadable(name)
        }
        return Attachment(
            kind: kind, name: name, file: file, size: UInt64(data.count),
            thumbnail: UIImage(data: data)?.preparingThumbnail(of: thumbnailSize)
        )
    }

    /// A new folder per attachment, so names never collide.
    private static func folder() throws(Failure) -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "Uploads", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw .unreadable(folder.lastPathComponent)
        }
        return folder
    }

    private static func stamp() -> String {
        Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
    }
}
