import PencilKit
import PoopalzCore
import SwiftUI

/// Something picked in the ring: an emoji, or a genmoji or sticker as a small PNG. `chosen` can also be a picture that's
/// already sent, to take it back.
enum Pick {
    case chosen(Chosen)
    case picture(Data)
    /// One you drew, which is what your poo looks like from then on if it's about your own.
    case drawing(Data)
}

/// The pictures pals have made for each other, kept while the app is open.
@MainActor @Observable
final class Pictures {
    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    /// A drawing that hasn't gone yet.
    var unsent = PKDrawing()
    @ObservationIgnored private let api: any PoopalzService
    @ObservationIgnored var drew: () -> Void = {}

    init(api: any PoopalzService) { self.api = api }

    /// Nil until it's here. It stays nil for one that isn't for you, or has been taken back.
    subscript(id: String?) -> UIImage? {
        guard let id else { return nil }
        if let image = images[id] { return image }
        fetch(id)
        return nil
    }

    func fetch(_ id: String) {
        guard images[id] == nil, asked.insert(id).inserted else { return }
        Task {
            for wait in [5.0, 30, 120, 600] {
                do { return images[id] = UIImage(data: try await api.picture(id: id)) } catch PoopalzServiceError.api(status: 404, _, _) { return } catch {
                    try? await Task.sleep(for: .seconds(wait))
                }
            }
            asked.remove(id)
        }
    }

    /// Sends a picture about a drop, so pals can see it wherever it lands. About one nobody has been told of, it stays here.
    /// If that or what you then `use` it for fails, a drawing is there to send again.
    func chosen(_ pick: Pick, about dropID: String?, use: (Chosen) async throws -> Void = { _ in }) async throws -> Chosen {
        switch pick {
        case .chosen(let chosen):
            try await use(chosen)
            return chosen
        case .picture(let png):
            let chosen = try await send(png, about: dropID, drawn: false)
            try await use(chosen)
            return chosen
        case .drawing(let png):
            // Off the paper at once, so you can start another while it goes.
            let going = unsent
            if dropID != nil { unsent = PKDrawing() }
            do {
                let chosen = try await send(png, about: dropID, drawn: true)
                drew()
                try await use(chosen)
                return chosen
            } catch {
                if unsent.strokes.isEmpty { unsent = going }
                throw error
            }
        }
    }

    private func send(_ png: Data, about dropID: String?, drawn: Bool) async throws -> Chosen {
        let id = if let dropID { try await api.sendPicture(png, about: dropID, drawn: drawn) } else { UUID().uuidString.lowercased() }
        images[id] = UIImage(data: png)
        return Chosen(picture: id)
    }

    func forget() { (images, asked, unsent) = ([:], [], PKDrawing()) }

    /// How wide one is, in pixels. Big enough for the biggest thing on the loo's screen.
    static let width: CGFloat = 192

    /// Drawn afresh, small and square, so nothing else in the file goes with it, such as where a photo was taken.
    static func small(_ image: UIImage) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, false, .standard)
        let scale = width / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: width), format: format).pngData { _ in
            image.draw(in: CGRect(x: (width - size.width) / 2, y: (width - size.height) / 2, width: size.width, height: size.height))
        }
    }
}

/// An emoji, or the picture in its place, as big as the text around it.
struct ChosenView: View {
    let chosen: Chosen
    /// How wide a picture is, when not as wide as body text.
    var side: CGFloat?
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var textSide: CGFloat = 26

    var body: some View {
        if let image = model.pictures[chosen.picture] {
            Image(uiImage: image).resizable().scaledToFit().frame(width: side ?? textSide, height: side ?? textSide)
                // Beside words, its middle sits level with theirs, as an emoji's does. By default its bottom edge sits on their line.
                .alignmentGuide(.firstTextBaseline) { $0.height * 0.7 }
        } else {
            Text(chosen.emoji)
        }
    }
}
