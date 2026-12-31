import Foundation
import OuroIdeas
import OuroIdeasService

/// "Got an idea?": the screens and the calls are Ouro UI's. Poopalz brings its questions and whose board it is.
struct IdeaBoards: Sendable {
    /// The board as one person sees it. Their code comes from our server with their account, so all their phones have the
    /// same ideas, and whoever signs in next on this one doesn't.
    var store: @Sendable (_ code: String) -> IdeasStore

    static let words = IdeasWords(
        app: "Poopalz",
        questions: ["is there a poo missing from the wheel?", "what do you wish your pals could see?", "what bugs you every single time?",
                    "what would make you laugh on the loo?", "what do you keep looking for and not finding?"],
        readBy: ["Cloudflare"])

    /// The board called `board` on our own service.
    static func service(_ board: String, at address: URL) -> IdeaBoards {
        IdeaBoards { code in
            var store = IdeasStore.service(board: board, phoneID: IdeasPhoneID(read: { code }, keep: { _ in }), at: address)
            // It looks up what you're still writing. Nothing you write leaves your phone before you press Send.
            store.find = nil
            return store
        }
    }

    /// A made-up board on this phone, for tests and pictures. An idea you send has its answer the next time it's looked at.
    /// `finished` puts one on it that's in: `yours` at the wheel, `in-sync` at the review, or somebody else's that's `new`.
    static func pretend(offline: Bool = false, finished: String? = nil) -> IdeaBoards {
        let board = PretendIdeas(offline: offline, finished: finished)
        return IdeaBoards { _ in board.store }
    }
}

/// Where in Poopalz a finished idea can open, by the name our service knows the place by. "Show me" on the board goes there, and
/// an `IdeaCaption` under the thing says "Your idea", or once "New: more outfits". For something new, add its place here, say in
/// `AppModel.show(_:)` how to get there, and put the caption under it as the wheel does.
enum IdeaPlace: String {
    case wheel
    case inSync = "in-sync"
}

extension IdeasStore {
    /// The same store, without the places this Poopalz doesn't have. "Show me" would do nothing there.
    func openingWhereItCan() -> IdeasStore {
        let plain = self
        var store = self
        store.load = {
            func known(_ spot: String?) -> String? { spot.flatMap(IdeaPlace.init)?.rawValue }
            var page = try await plain.load()
            for index in page.yours.indices { page.yours[index].spot = known(page.yours[index].spot) }
            for index in page.others.indices { page.others[index].spot = known(page.others[index].spot) }
            if known(page.new?.spot) == nil { page.new = nil }
            return page
        }
        return store
    }

    /// The same store, which runs `first` before anything new goes up. When that fails, nothing is sent.
    func asking(_ first: @escaping @Sendable () async throws -> Void) -> IdeasStore {
        let plain = self
        var store = self
        store.send = { try await first(); return try await plain.send($0) }
        store.changeWords = { try await first(); return try await plain.changeWords($0, $1) }
        store.yes = { try await first(); return try await plain.yes($0) }
        store.want = { try await first(); return try await plain.want($0, $1) }
        store.report = { try await first(); try await plain.report($0) }
        return store
    }
}

actor PretendIdeas {
    private let offline: Bool
    private var page = IdeasPage(others: [
        IdeasOther(id: "sound", words: "a different plop for every kind", place: .in),
        IdeasOther(id: "seat", words: "let me pick the colour of the seat", place: .building),
        IdeasOther(id: "water", words: "nudge me to drink some water after a rough one", line: "You'd get a nudge an hour later."),
        IdeasOther(id: "map", words: "show me which loo i use most", canReport: false),
    ], readBy: ["Cloudflare"])

    init(offline: Bool, finished: String? = nil) {
        self.offline = offline
        if finished == "yours" {
            page.yours = [IdeasMine(id: "hat", words: "a poo with a little hat", state: .in, spot: IdeaPlace.wheel.rawValue, unseen: true)]
        } else if finished == "in-sync" {
            page.yours = [IdeasMine(id: "pal-sync", words: "which pal you go at the same time as most", state: .in,
                                    spot: IdeaPlace.inSync.rawValue, unseen: true)]
        } else if finished == "new" {
            page.others.insert(IdeasOther(id: "hat", words: "a poo with a little hat", place: .in, spot: IdeaPlace.wheel.rawValue), at: 0)
            page.new = IdeasNew(id: "hat", spot: IdeaPlace.wheel.rawValue, name: "his little hat")
        }
    }

    nonisolated var store: IdeasStore {
        IdeasStore(load: { try await self.load() }, send: { try await self.send($0) }, yes: { try await self.yes($0) },
                   changeWords: { try await self.change($0, $1) }, takeDown: { try await self.takeDown($0) },
                   takeAllBack: { try await self.takeAllBack() }, want: { try await self.want($0, $1) },
                   report: { try await self.report($0) }, saw: { try await self.saw($0) }, picture: { _ in throw URLError(.fileDoesNotExist) })
    }

    private func reach() throws { if offline { throw URLError(.notConnectedToInternet) } }

    private func load() throws -> IdeasPage {
        try reach()
        let now = page
        for index in page.yours.indices where page.yours[index].state == .sent {
            page.yours[index] = IdeasMine(id: page.yours[index].id, words: page.yours[index].words, state: .asked,
                                          line: "You'd find it on the wheel, between two of the others.", unseen: true)
        }
        return now
    }

    private func send(_ draft: IdeasDraft) throws -> IdeasMine {
        try reach()
        if let mine = page.yours.first(where: { $0.id == draft.id }) { return mine }
        let mine = IdeasMine(id: draft.id, words: draft.words)
        page.yours.insert(mine, at: 0)
        return mine
    }

    private func replace(_ id: String, _ new: (IdeasMine) -> IdeasMine) throws -> IdeasMine {
        try reach()
        guard let index = page.yours.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That idea isn't here any more.") }
        page.yours[index] = new(page.yours[index])
        return page.yours[index]
    }

    private func yes(_ id: String) throws -> IdeasMine { try replace(id) { IdeasMine(id: $0.id, words: $0.words, state: .yes, line: $0.line) } }
    private func change(_ id: String, _ words: String) throws -> IdeasMine { try replace(id) { IdeasMine(id: $0.id, words: words) } }

    private func takeDown(_ id: String) throws {
        try reach()
        page.yours.removeAll { $0.id == id }
    }

    private func takeAllBack() throws {
        try reach()
        page.yours = []
        page.others = page.others.map { Self.wanting($0, false) }
    }

    private func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        try reach()
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That idea isn't here any more.") }
        page.others[index] = Self.wanting(page.others[index], wanted)
        return page.others[index]
    }

    private static func wanting(_ other: IdeasOther, _ wanted: Bool) -> IdeasOther {
        IdeasOther(id: other.id, words: other.words, place: other.place, answer: other.answer, line: other.line, wanted: wanted,
                   count: wanted ? 2 : nil, canReport: other.canReport)
    }

    private func report(_ id: String) throws {
        try reach()
        page.others.removeAll { $0.id == id }
    }

    private func saw(_ ideas: [IdeasSeen]) throws {
        try reach()
        for index in page.yours.indices where ideas.contains(where: { $0.id == page.yours[index].id }) { page.yours[index].unseen = false }
        if ideas.contains(where: { $0.id == page.new?.id }) { page.new = nil }
    }
}
