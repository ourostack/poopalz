import OuroA2UI
import OuroIdeas
import SwiftUI

/// `App.IdeaBoard` in pages/parts/App.IdeaBoard.json: Ouro UI's own board, on made-up ideas.
struct IdeaBoardPart: View {
    let part: OuroScreenPartContent
    @Environment(\.scenePhase) private var phase
    private var ideas: Ideas { Kept.ideas(for: part) }

    var body: some View {
        IdeasBoard(ideas)
            // It's a whole page that scrolls, and the page it's on does that already. Its edges are the page's too.
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, -20)
            .padding(.vertical, -12)
            .onChange(of: ideas.screen != .board, initial: true) { was, isOnYours in
                if was || isOnYours { part.emit("turn", ["yours": .bool(isOnYours)]) }
            }
            .task { await openWhatWaits() }
            // An answer takes minutes, so it looks again when you come back to the app.
            .onChange(of: phase) { if phase == .active { Task { await ideas.refresh() } } }
    }

    /// As today's Me does: it opens on a question that's waiting, and goes to what's in only if that's known soon enough that
    /// you're still looking. Neither happens once you've begun to write.
    private func openWhatWaits() async {
        let draft = ideas.draft, came = ContinuousClock.now
        if ideas.isLoading {
            while ideas.isLoading, (try? await Task.sleep(for: .milliseconds(50))) != nil {}
        } else {
            await ideas.refresh()
        }
        guard !Task.isCancelled, ideas.draft == draft, came.duration(to: .now) < .seconds(3) || ideas.yours.contains(where: { $0.state == .asked }) else { return }
        _ = await ideas.open()
    }

    /// Outlasts the page, so a half-written idea is still there when you come back.
    @MainActor private enum Kept {
        static var ideas: Ideas?
        static var part: OuroScreenPartContent?

        static func ideas(for part: OuroScreenPartContent) -> Ideas {
            self.part = part
            if let ideas { return ideas }
            func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }
            let words = IdeasWords(app: part.node.props["app"]?.string ?? "", questions: list("questions"), readBy: list("readBy"))
            let made = Ideas(words: words, store: IdeaBoards.pretend(finished: "new").store("").openingWhereItCan()) { place in
                Self.part?.emit("open", ["place": .string(place)])
            }
            ideas = made
            return made
        }
    }
}
