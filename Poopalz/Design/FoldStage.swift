import OuroHX
import SwiftUI

/// Reads how the phone is held and hands its content the ``Stage``. The reading sits behind the content, so an
/// ordinary iPhone lays out exactly as it did without it.
struct FoldStage<Content: View>: View {
    @ViewBuilder var content: (Stage, OuroHinge) -> Content

    @State private var hinge: OuroHinge = .none
    @State private var reading: Reading?

    private struct Reading: Equatable {
        var size: CGSize
        var regions: [OuroFoldRegion]
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                Color.clear
                    .onChange(of: Reading(size: proxy.size, regions: OuroFoldReader<EmptyView>.divisions(in: proxy)), initial: true) { _, new in
                        reading = new
                    }
            }
            .accessibilityHidden(true)
            if let reading {
                let stage = Stage.resolve(size: reading.size, hinge: hinge, regions: reading.regions, forced: Stage.forced)
                content(stage, hinge)
                    .environment(\.ouroFoldPosture, stage.posture)
            }
        }
        .ouroHinge($hinge)
    }
}

extension Stage {
    /// The pose this launch asks for with `-PoopalzPosture book|tall|tabletop|closed` (Debug builds only).
    static var forced: Forced? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "PoopalzPosture").flatMap(Forced.init(rawValue:))
        #else
        nil
        #endif
    }
}

/// The strip over the hinge: brown, like the binding of a book, and darker in the crease the more the phone is bent.
/// Nothing to read or tap ever sits on it.
struct Spine: View {
    enum Direction { case upright, across }
    var direction: Direction
    /// 0 lying flat to 1 bent to a right angle (`OuroHinge.bend`).
    var bend: Double

    var body: some View {
        Palette.brown
            .overlay {
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.16 + 0.3 * bend), .black.opacity(0)],
                               startPoint: direction == .upright ? .leading : .top,
                               endPoint: direction == .upright ? .trailing : .bottom)
            }
            .ignoresSafeArea()
            .foldMarker()
    }
}

private extension View {
    /// In Debug builds the fold is an accessibility element, so a UI test can check that nothing crosses it
    /// (Ouro Feel's `clearsTheFold`). In a shipped build it is hidden: VoiceOver has nothing to say about a hinge.
    @ViewBuilder func foldMarker() -> some View {
        #if DEBUG
        accessibilityElement().accessibilityLabel("Fold").accessibilityIdentifier("ouro.fold")
        #else
        accessibilityHidden(true)
        #endif
    }
}
