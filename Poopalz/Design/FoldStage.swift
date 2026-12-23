import OuroHX
import SwiftUI

/// Hands its content the ``Stage`` from Ouro UI's fold reader, which also draws a fold sheet on the page of a book that
/// opened it. A pose a Debug launch asks for has no fold behind it, so it is laid out here and its sheets are the system's.
struct FoldStage<Content: View>: View {
    @ViewBuilder var content: (Stage, OuroHinge) -> Content

    var body: some View {
        if let forced = Stage.forced {
            GeometryReader { proxy in
                let stage = Stage.resolve(size: proxy.size, hinge: .none, regions: [], forced: forced)
                content(stage, .none)
                    .environment(\.ouroFoldPosture, stage.posture)
            }
        } else {
            OuroFoldReader(rules: Stage.rules) { posture, hinge in content(Stage(posture, hinge: hinge), hinge) }
        }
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
