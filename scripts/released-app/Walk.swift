import Foundation
import FoundationNetworking
import PoopalzCore

// Riley and Jordan's first run, as the app's own client asks for it and reads the answers. An answer the client can't read
// throws, and stops the walk there. run.mjs starts the API, and holds the loo's lines.

struct Wrong: Error, CustomStringConvertible { var description: String }

func expect(_ holds: Bool, _ what: String) throws { if !holds { throw Wrong(description: what) } }

func ask(_ url: String, token: String? = nil, body: Data? = nil) async throws -> (Int, Data) {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(url)")!)
    request.httpMethod = body == nil ? "GET" : "POST"
    request.httpBody = body
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    let (data, response) = try await URLSession.shared.data(for: request)
    return ((response as! HTTPURLResponse).statusCode, data)
}

struct Person {
    let name: String
    let tokens = MemoryTokenStore()
    var api: HTTPPoopalzService { HTTPPoopalzService(base: URL(string: "http://127.0.0.1:8791")!, tokens: tokens) }

    /// Asks for a code by email and types it, as the app does.
    func signIn() async throws -> SignInResult {
        let (address, verifier) = ("\(name.lowercased()).walk@example.com", UUID().uuidString)
        // The last code sent there is still on offer until this one's email comes.
        let last = try await ask("8790/code?to=\(address)")
        try await api.sendSignInCode(to: address, challenge: EmailHash.of(verifier.lowercased()))
        for _ in 0..<60 {
            let (status, code) = try await ask("8790/code?to=\(address)")
            if status == 200, last.0 != 200 || code != last.1 { return try await api.signIn(.code(String(decoding: code, as: UTF8.self), verifier: verifier.lowercased())) }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw Wrong(description: "no sign-in code came for \(name)")
    }

    /// The path is the one `HTTPPoopalzService.play` asks for. It's here so that each build brings its own.
    func goIn(_ drop: String) async throws {
        let path = "/v1/drops/\(drop)/play?loo=anyone".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        try expect(try await ask("8792/open?who=\(name)&path=\(path)", token: tokens.token()).0 == 200, "\(name) couldn't get in to the loo")
    }

    func say(_ said: PlaySaid) async throws { _ = try await ask("8792/say?who=\(name)", body: JSONEncoder.poopalz.encode(said)) }

    /// Waits for a message like this. One the client can't read is no use to anybody, so it stops the walk.
    func hears<T>(_ what: String, _ matches: (PlayHeard) -> T?) async throws -> T {
        for _ in 0..<150 {
            let (status, text) = try await ask("8792/heard?who=\(name)")
            guard status == 200 else { try await Task.sleep(for: .milliseconds(200)); continue }
            do { if let found = matches(try JSONDecoder.poopalz.decode(PlayHeard.self, from: text)) { return found } } catch {
                throw Wrong(description: "\(name)'s app can't read \(String(decoding: text, as: UTF8.self)): \(error)")
            }
        }
        throw Wrong(description: "\(name) never heard \(what)")
    }
}

func step<T>(_ what: String, _ does: () async throws -> T) async throws -> T {
    print("- \(what)")
    return try await does()
}

@main struct Walk {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        do { try await walk() } catch {
            print("STOPPED: \(error)")
            exit(1)
        }
    }

    static func walk() async throws {
        let (riley, jordan) = (Person(name: "Riley"), Person(name: "Jordan"))
        for (person, handle) in [(riley, "riley-walk"), (jordan, "jordan-walk")] {
            try await step("\(person.name) signs up with a code, and picks a handle") {
                guard case .isNew(let proof, let foundBy) = try await person.signIn() else { throw Wrong(description: "someone new was taken for somebody else") }
                try expect(foundBy.contains("email"), "foundBy is \(foundBy)")
                try expect(try await person.api.checkHandle(handle).available, "a free handle isn't available")
                let made = try await person.api.createAccount(name: person.name, handle: handle, proof: proof, findable: false)
                try expect(made.handle == handle && person.tokens.token() != nil, "the account came back wrong")
                try expect(try await person.api.me().id == made.id, "me is somebody else")
                try await person.api.registerDevice(apnsToken: String(repeating: person.name == "Riley" ? "a1" : "b2", count: 32), environment: "sandbox")
            }
        }
        let code = try await step("Riley makes an invite, and Jordan sees who it's from") {
            let invite = try await riley.api.createInvite()
            try expect(try await jordan.api.inviter(code: invite.code).name == "Riley", "the invite is from somebody else")
            return invite.code
        }
        let pal = try await step("Jordan joins, and both have a pal") {
            let pal = try await jordan.api.addPal(inviteCode: code)
            try expect(try await jordan.api.pals().pals.map(\.name) == ["Riley"], "Riley isn't Jordan's pal")
            try expect(try await riley.api.pals().pals.map(\.name) == ["Jordan"], "Jordan isn't Riley's pal")
            return pal
        }
        let first = UUID().uuidString
        let dropped = try await step("Riley drops one, and a repeat of it is the same one") {
            func send() async throws -> Drop { try await riley.api.sendDrop(type: .goodOl, to: .all, clientID: first, at: nil, live: nil, too: nil, loo: .anyone, says: Says(line: 0), brewed: nil) }
            let drop = try await send()
            try expect(drop.recipientCount == 1, "it went to \(drop.recipientCount ?? -1) pals")
            try expect(try await send().id == drop.id, "sent twice, it's two")
            return drop.id
        }
        let seat = try await step("Riley sits down, and the feed says so to Jordan") {
            try await riley.goIn(dropped)
            let seat = try await riley.hears("hello") { if case .hi(let you, _, _, _, _, _, _, _) = $0 { you } else { nil } }
            var page = try await jordan.api.feed(before: nil, limit: 30)
            for _ in 0..<20 where page.items.first?.here != true {
                try await Task.sleep(for: .milliseconds(250))
                page = try await jordan.api.feed(before: nil, limit: 30)
            }
            try expect(page.items.count == 1 && page.items[0].id == dropped && page.items[0].here == true && !page.items[0].mine, "Jordan's feed is \(page.items)")
            return seat
        }
        try await step("Jordan comes in, and each sees the other and what they throw") {
            try await jordan.goIn(dropped)
            let theirs = try await jordan.hears("hello") { if case .hi(let you, _, _, let people, _, _, _, _) = $0, people.contains(where: { $0.name == "Riley" }) { you } else { nil } }
            _ = try await riley.hears("that Jordan is here") { if case .who(let people, _) = $0, people.contains(where: { $0.name == "Jordan" }) { true } else { nil } }
            for (from, to, by) in [(jordan, riley, theirs), (riley, jordan, seat)] {
                let thing = PlayThing(id: PlayThing.newID(), kind: .goodOl, by: by, x: 0.4, y: 0.9, vx: 0.2, vy: -2)
                try await from.say(.put(thing, chucked: true))
                _ = try await to.hears("\(from.name)'s fling") { if case .put(let got) = $0, got.id == thing.id, got.by == by { true } else { nil } }
            }
        }
        try await step("Jordan reacts, and Riley sees who and what") {
            try await jordan.api.react(dropID: dropped, emoji: Chosen("🔥"), thrown: false)
            let reactions = try await riley.api.feed(before: nil, limit: 30).items.first { $0.id == dropped }?.reactions
            try expect(reactions?.map(\.emoji) == ["🔥"] && reactions?.first?.from.name == "Jordan", "Riley's feed has \(String(describing: reactions))")
        }
        try await step("Riley flushes, and Jordan is told it's over") {
            try await riley.say(.bye)
            _ = try await jordan.hears("that it's over") { if case .over = $0 { true } else { nil } }
        }
        try await step("Riley signs in on a new phone, and it's the same Riley") {
            let phone = Person(name: "Riley")
            guard case .signedIn(let me) = try await phone.signIn() else { throw Wrong(description: "Riley was taken for someone new") }
            try expect(me.id == pal.id, "it's a different Riley")
        }
        try await step("Riley deletes it, and it's gone from Jordan's feed") {
            try await riley.api.deleteDrop(key: first)
            try expect(try await jordan.api.feed(before: nil, limit: 30).items.isEmpty, "it's still there")
        }
    }
}
