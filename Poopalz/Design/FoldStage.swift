import OuroHX
import SwiftUI

/// Hands its content the ``Stage`` from Ouro UI's fold reader, which also draws a fold sheet on the page of a book that
/// opened it. A pose a Debug launch asks for has no fold behind it, so it is laid out here and its sheets are the system's.
///
/// The stage is worked out from the whole screen, keyboard or no keyboard. What a keyboard leaves of an open Duo held tall
/// is wider than it is tall, so measuring that gave the app another layout, which took the text box and its keyboard away,
/// which gave the first layout back, without end (#366).
struct FoldStage<Content: View>: View {
    @ViewBuilder var content: (Stage, OuroHinge) -> Content
    /// The size with no keyboard up. Nil until measured.
    @State private var whole: CGSize?

    var body: some View {
        GeometryReader { proxy in
            let size = Stage.whole(whole, visible: proxy.size, below: proxy.safeAreaInsets.bottom)
            if let forced = Stage.forced {
                let stage = Stage.resolve(size: size, hinge: .none, regions: [], forced: forced)
                content(stage, .none)
                    .environment(\.ouroFoldPosture, stage.posture)
            } else {
                OuroFoldReader(rules: Stage.rules) { _, hinge in
                    let stage = Stage.resolve(size: size, hinge: hinge, regions: OuroFoldReader<EmptyView>.divisions(in: proxy))
                    content(stage, hinge)
                        .environment(\.ouroFoldPosture, stage.posture)
                }
            }
        }
        .background {
            Color.clear
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { whole = $0 }
                .ignoresSafeArea(.keyboard)
                .accessibilityHidden(true)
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
