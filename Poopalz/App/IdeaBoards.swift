import AccountKit
import Foundation
import OuroIdeas
import OuroIdeasService

/// "Got an idea?": the screens and the calls are Ouro UI's. Poopalz brings its questions and whose board it is.
///
/// Your ideas go with your account, so whoever signs in next on this phone doesn't get them, and your next phone does.
struct IdeaBoards: Sendable {
    /// The board as this account sees it.
    var store: @Sendable (_ accountID: String) -> IdeasStore
    /// Drops what says which ideas are this account's.
    var forget: @Sendable (_ accountID: String) throws -> Void

    static let words = IdeasWords(
        app: "Poopalz",
        questions: ["is there a poo missing from the wheel?", "what do you wish your pals could see?", "what bugs you every single time?",
                    "what would make you laugh on the loo?", "what do you keep looking for and not finding?"],
        readBy: ["Cloudflare"])

    /// The board called `board` on our own service.
    static func service(_ board: String, at address: URL) -> IdeaBoards {
        IdeaBoards(store: { .service(board: board, phoneID: phoneID(for: $0, on: board), at: address) },
                   forget: { try keychain(for: $0, on: board).delete() })
    }

    /// A random code that says which ideas are whose. iCloud Keychain brings it to your next phone, and our own servers
    /// never get it, so they can't tell which ideas are yours.
    private static func keychain(for accountID: String, on board: String) -> AccountKeychain {
        AccountKeychain(service: "com.poopalz.app.ideas", account: "\(accountID).\(board)", synced: true)
    }

    private static func phoneID(for accountID: String, on board: String) -> IdeasPhoneID {
        let item = keychain(for: accountID, on: board)
        return IdeasPhoneID(read: { try item.read().map { String(decoding: $0, as: UTF8.self) } }, keep: { try item.save(Data($0.utf8)) })
    }

    /// A made-up board on this phone, for tests and pictures. An idea you send has its answer the next time it's looked at.
    static func pretend(offline: Bool = false) -> IdeaBoards {
        let board = PretendIdeas(offline: offline)
        return IdeaBoards(store: { _ in board.store }, forget: { _ in })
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

    init(offline: Bool) { self.offline = offline }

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
    }
}
