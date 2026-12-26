import Observation
import UIKit

/// One picture for each poo in your log. They stay in this folder on this phone: never sent, backed up or looked at.
/// Named by the log entry, so whoever signs in next, with a log of their own, has no way to one.
@MainActor @Observable
final class PrivatePictures {
    private let folder: URL
    /// Counts changes, so a page showing one looks again.
    private(set) var changes = 0

    /// `folder` is kept out of the phone's own backup, like the log it's beside.
    init(beside log: URL) { folder = log.deletingLastPathComponent().appendingPathComponent("pictures", isDirectory: true) }

    private func file(_ entry: UUID) -> URL { folder.appendingPathComponent("\(entry.uuidString).jpg") }

    func has(_ entry: UUID) -> Bool {
        _ = changes
        return FileManager.default.fileExists(atPath: file(entry).path)
    }

    /// Nil while the phone is locked, too.
    func picture(of entry: UUID) -> UIImage? { UIImage(contentsOfFile: file(entry).path) }

    /// `small` is what ``small(_:)`` made.
    func keep(_ small: Data, for entry: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try small.write(to: file(entry), options: [.atomic, .completeFileProtection])
        changes += 1
    }

    func delete(_ entries: some Sequence<UUID>) {
        for entry in entries { try? FileManager.default.removeItem(at: file(entry)) }
        changes += 1
    }

    /// Slow for a big photo, so not on the main thread. Drawn afresh, so nothing else in the file is kept, such as where it was taken.
    nonisolated static func small(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 1600 / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
