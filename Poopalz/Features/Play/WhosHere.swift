import OuroHX
import PoopalzCore
import SwiftUI

/// Everybody in the loo, in a row, just you to start with: their initials in a ring of their colour, so nobody looks like
/// something that was thrown, and what they dropped (or 👀) in the corner. A face hops when its owner throws something. Tap one to block or report them.
struct WhosHere: View {
    let room: PlayRoom
    /// Little room, so smaller faces and no names.
    let compact: Bool
    let onAsk: (_ person: PlayPerson, _ report: Bool) -> Void
    @State private var width: CGFloat = 320
    /// Whoever threw last. With too many for names only theirs shows, or they'd cover each other.
    @State private var latest: Int?
    /// A line of `Face`'s name.
    @ScaledMetric(relativeTo: .caption) private var nameHeight: CGFloat = 16
    /// On each side, so a face knows where it is over the play area.
    static let margin: CGFloat = 20

    var body: some View {
        // You, until the line is up. A 🚨 isn't a poo yet.
        let you = PlayPerson(seat: room.seat, poo: room.isPooping && room.kind != .warning, kind: room.isPooping ? room.kind : nil)
        let all = room.people.isEmpty ? [you] : PlayWords.inOrder(room.people, you: room.seat)
        let named = all.count <= 5 && !compact
        let side: CGFloat = compact || all.count > 8 ? 34 : named ? 46 : 38
        let gap: CGFloat = 6
        // A few share the whole row, so there's room for their names.
        let cell = named ? min(110, (width + gap) / CGFloat(max(1, all.count)) - gap) : side
        let fits = max(2, Int((width + gap) / (cell + gap)))
        let shown = named || all.count <= fits ? all : Array(all.prefix(fits - 1))
        HStack(alignment: .top, spacing: gap) {
            ForEach(shown) { person in
                Face(person: person, isYou: person.seat == room.seat, side: side, nameWidth: named ? cell : nil, hops: room.hops[person.seat] ?? 0, splats: room.splats[person.seat] ?? 0, isLatest: person.seat == latest, isLate: person.seat != shown.first?.seat && shown.suffix(shown.count / 2).contains { $0.seat == person.seat }) { onAsk(person, $0) }
                    .transition(.scale.combined(with: .opacity))
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("faces")) }) { face in
                        let across = width + 2 * Self.margin
                        room.faces[person.seat] = (face.minX + Self.margin) / across ... (face.maxX + Self.margin) / across
                    }
            }
            if shown.count < all.count {
                Text("+\(all.count - shown.count)")
                    .font(.poopalz(.footnote, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .minimumScaleFactor(0.6)
                    .frame(width: side, height: side)
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: room.hops) { old, new in latest = new.first { $0.value != old[$0.key] }?.key ?? latest }
        // As tall for thirty as for one.
        .frame(height: compact ? 34 : 50 + nameHeight, alignment: .top)
        .coordinateSpace(.named("faces"))
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        // Not when a face disappears: on a fold, the row it was in goes after the new one has said where they are.
        .onChange(of: shown.map(\.seat), initial: true) { _, seats in room.faces = room.faces.filter { seats.contains($0.key) } }
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: all.map(\.seat))
        // One line to hear, not thirty. The faces' menus are its actions.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PlayWords.row(all, you: room.seat))
        .accessibilityActions {
            ForEach(shown.filter { $0.seat != room.seat }) { person in
                Button("Chuck one at \(PlayWords.name(person))") { room.lob(at: person.seat) }
            }
            ForEach(all.filter { $0.seat != room.seat }) { person in
                Button("Block \(PlayWords.name(person))") { onAsk(person, false) }
                Button("Report \(PlayWords.name(person))") { onAsk(person, true) }
            }
        }
        .accessibilityIdentifier("play.here")
    }
}

/// "Block Jordan?", over the whole loo.
struct Parting: ViewModifier {
    let asked: (person: PlayPerson, loo: String, report: Bool)?
    @Binding var isAsking: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.poopalzConfirm(question, isPresented: $isAsking, description: words, confirmLabel: asked?.report == true ? "Report and block" : "Block", tone: .destructive) {
            guard let asked else { return }
            try await model.block(asked.person, in: asked.loo, report: asked.report)
        }
    }

    private var question: String { asked.map { "\($0.report ? "Report" : "Block") \($0.person.name ?? "them")?" } ?? "Block them?" }

    private var words: String {
        guard let asked else { return "" }
        let look = asked.report ? "We'll look at their name and handle within a day. " : ""
        let end = asked.person.name == nil ? "You won't end up in the same loo again." : "You'll stop being pals, and neither of you can add the other again."
        return look + end + (asked.report ? " We won't tell them it was you." : " We won't tell them.")
    }
}

private struct Face: View {
    let person: PlayPerson
    let isYou: Bool
    let side: CGFloat
    /// How much room there is for a name under the face. Nil when there are too many people for names.
    let nameWidth: CGFloat?
    let hops: Int
    /// How many times it's had one in the face.
    let splats: Int
    let isLatest: Bool
    /// In the second half of the row.
    let isLate: Bool
    let onAsk: (_ report: Bool) -> Void
    @State private var justHopped = false
    @State private var isSplatted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.playHues) private var hues
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if isYou {
                face
            } else {
                Menu {
                    Button("Block", systemImage: "hand.raised", role: .destructive) { onAsk(false) }
                    Button("Report", systemImage: "flag", role: .destructive) { onAsk(true) }
                } label: { face }
                .buttonStyle(.plain)
            }
        }
        // Its name goes over its neighbours.
        .zIndex(justHopped ? 1 : 0)
    }

    private var face: some View {
        VStack(spacing: 2) {
            circle
            // Gone at once when the row fills up, or it fades across its neighbours.
            if let nameWidth { name.minimumScaleFactor(0.6).frame(width: nameWidth).transition(.identity) }
        }
        .contentShape(.rect)
        .onChange(of: hops) { justHopped = true }
        .task(id: hops) {
            guard hops > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { justHopped = false }
        }
    }

    private var name: some View {
        Text(isYou ? "You" : PlayWords.name(person))
            .font(.poopalz(.caption, weight: .bold))
            .foregroundStyle(Palette.cocoa)
            .lineLimit(1)
    }

    @ViewBuilder private var initials: some View {
        // Your name is under it when there's room.
        if isYou, nameWidth == nil {
            Text("You")
        } else if let name = isYou ? model.displayName : person.name {
            Text(OuroAvatarMetrics.initials(name))
        } else {
            Image(systemName: "person.fill")
        }
    }

    private var circle: some View {
        let hue = hues[person.hue % hues.count]
        return initials
            .font(.system(size: side * 0.36, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.cocoa)
            .frame(width: side, height: side)
            .background(hue.opacity(0.2), in: .circle)
            .background(Palette.card, in: .circle)
            .opacity(person.asleep ? 0.5 : 1)
            .overlay {
                Circle().strokeBorder(hue, lineWidth: justHopped && reduceMotion ? 6 : 3)
            }
            .overlay(alignment: .bottomTrailing) {
                ChosenView(chosen: Chosen(PlayWords.emoji(person), picture: person.picture), side: side * 0.42)
                    .font(.system(size: side * 0.36))
                    .opacity(person.asleep ? 0.5 : 1)
                    .offset(x: side * 0.16, y: side * 0.06)
            }
            .overlay(alignment: .topTrailing) {
                if person.asleep { Text("💤").font(.system(size: side * 0.34)).offset(x: side * 0.12, y: -side * 0.1) }
            }
            .overlay {
                if isSplatted { Text("💩").font(.system(size: side * 0.95)).transition(reduceMotion ? .opacity : .scale(scale: 2.2).combined(with: .opacity)) }
            }
            .task(id: splats) {
                guard splats > 0 else { return }
                withAnimation(.spring(response: 0.2, dampingFraction: 0.5)) { isSplatted = true }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { withAnimation { isSplatted = false } }
            }
            .sensoryFeedback(trigger: splats) { _, _ in isYou ? .impact(weight: .heavy) : nil }
            .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : hops) { face, height in
                face.offset(y: -height)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(side * 0.2, duration: 0.1)
                    SpringKeyframe(0, duration: 0.3, spring: .bouncy)
                }
            }
            // Very large, it runs in from the edge of the screen.
            .overlay(alignment: !textSize.isAccessibilitySize ? .top : isLate ? .topTrailing : .topLeading) {
                // Too many for names, so a name shows while its owner is throwing.
                if nameWidth == nil, justHopped, isLatest {
                    // It's only there a second, and any larger it would cover what the loo says.
                    name.dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize()
                        .padding(.horizontal, 6)
                        .background(Palette.cream, in: .capsule)
                        .offset(y: side - 8)
                }
            }
    }
}

extension EnvironmentValues {
    /// Ouro's eight avatar colours, for the people in a loo: `PlayPerson.hue` picks one.
    @Entry var playHues: [Color] = [.brown]
}

/// Puts the theme's avatar colours where the faces and what they throw can use them.
struct PlayHues: ViewModifier {
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let c = OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast).colors
        content.environment(\.playHues, [c.avatar1, c.avatar2, c.avatar3, c.avatar4, c.avatar5, c.avatar6, c.avatar7, c.avatar8])
    }
}

/// What the loo says about who's in it. A name and a kind only ever come from the server for pals who were told.
enum PlayWords {
    /// "Jordan", "Dana's pal" or "Somebody".
    static func name(_ person: PlayPerson) -> String { person.name ?? person.pal.map { "\($0)'s pal" } ?? "Somebody" }

    /// What's on their face: what they dropped, a plain one if you weren't told, 🚨 for one that's brewing, or eyes if they only came to look.
    static func emoji(_ person: PlayPerson) -> String { person.poo ? (person.kind ?? .goodOl).emoji : isBrewing(person) ? PooType.warning.emoji : "👀" }

    static func isBrewing(_ person: PlayPerson) -> Bool { !person.poo && person.kind == .warning }

    /// You, then people you know, then the rest.
    static func inOrder(_ people: [PlayPerson], you: Int) -> [PlayPerson] {
        func rank(_ one: PlayPerson) -> Int { one.seat == you ? 0 : one.name != nil ? 1 : one.pal != nil ? 2 : 3 }
        return people.sorted { (rank($0), $0.seat) < (rank($1), $1.seat) }
    }

    /// "Jordan is here!", "Jordan, 2 of Dana's pals and somebody are here!".
    static func here(_ people: [PlayPerson]) -> String {
        let words = list(people) { $0.name ?? "" }
        return "\(words.prefix(1).uppercased())\(words.dropFirst()) \(areHere(people))"
    }

    /// The pal you came to see had flushed, so they're back.
    static func areHere(_ people: [PlayPerson]) -> String { people.count > 1 ? "are here!" : people.first?.host == true ? "is back!" : "is here!" }

    /// The whole row, for VoiceOver.
    static func row(_ people: [PlayPerson], you: Int) -> String {
        "Here: " + list(people.filter { $0.seat != you }, after: ["you"]) { one in
            (one.name ?? "") + (isBrewing(one) ? ", with one brewing" : one.kind.map { ", having \($0.one)" } ?? "") + (one.asleep ? ", phone away" : "")
        }
    }

    private static func list(_ people: [PlayPerson], after first: [String] = [], _ known: (PlayPerson) -> String) -> String {
        let strangers = Dictionary(grouping: people.filter { $0.name == nil }, by: \.pal)
        let through = strangers.keys.compactMap(\.self).sorted().map { pal in strangers[pal]!.count == 1 ? "\(pal)'s pal" : "\(strangers[pal]!.count) of \(pal)'s pals" }
        let rest = strangers[nil]?.count ?? 0
        let all = first + people.filter { $0.name != nil }.map(known) + through + (rest == 0 ? [] : [rest == 1 ? "somebody" : "\(rest) others"])
        return all.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    /// The moment one more starts.
    static func synced(_ pooping: [PlayPerson]) -> String {
        switch pooping.count {
        case ...2: return "Poop synced! " + pooping.map(emoji).joined()
        case 3: return "TRIPLE POOP!"
        default:
            let spell = NumberFormatter()
            (spell.numberStyle, spell.locale) = (.spellOut, Locale(identifier: "en_US"))
            return "\((spell.string(from: pooping.count as NSNumber) ?? "\(pooping.count)").uppercased()) ON THE THRONE!"
        }
    }

    /// Who, in few enough words for the big line: "Jordan", "Jordan and Maya", "Jordan and 4 others".
    static func few(_ people: [PlayPerson]) -> String {
        let people = inOrder(people, you: -1)
        guard let first = people.first else { return "Nobody" }
        if people.count == 1 { return name(first) }
        if first.name == nil, first.pal == nil { return "\(people.count) people" }
        if people.count == 2, people[1].name != nil { return "\(name(first)) and \(name(people[1]))" }
        return "\(name(first)) and \(people.count - 1) other\(people.count == 2 ? "" : "s")"
    }

    /// Whether you're alone, and if not, who's with you.
    static func company(_ people: [PlayPerson], you: Int) -> String {
        let others = people.filter { $0.seat != you }
        let awake = others.filter { !$0.asleep }
        if others.isEmpty { return "Just you and your poo" }
        return awake.isEmpty ? "Just you for now" : "\(few(awake)) \(awake.count == 1 ? "is" : "are") in here with you"
    }

    /// What they're doing there, under who they are.
    static func doing(_ people: [PlayPerson], you: Int) -> String {
        let others = people.filter { $0.seat != you }
        let awake = others.filter { !$0.asleep }
        // The poos have faces, so it says what somebody coming in looks like.
        if others.isEmpty { return "If a pal pops in, you'll see their name up there." }
        if awake.isEmpty { return others.count == 1 ? "\(name(others[0]))'s phone is away 💤" : "Their phones are away 💤" }
        if awake.count == 1, let one = awake.first {
            if one.poo, let me = people.first(where: { $0.seat == you }), me.poo { return synced([me, one]) }
            if one.poo { return one.kind.map { "Having \($0.one) \($0.emoji)" } ?? "Pooping too 💩" }
            return isBrewing(one) ? "Has one brewing 🚨" : one.host == true ? "Back to see you 👀" : "Popped in to keep you company 👀"
        }
        let here = people.filter { !$0.asleep }
        let (pooping, brewing) = (here.filter(\.poo).count, here.filter(isBrewing).count)
        return [(pooping, "pooping"), (brewing, "brewing"), (here.count - pooping - brewing, "watching")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }

    /// The smaller line. While the big one is about something else, it says who's here instead, so that's always on the screen.
    @MainActor static func under(_ room: PlayRoom) -> String {
        let (who, what) = (company(room.people, you: room.seat), doing(room.people, you: room.seat))
        guard let headline = room.headline, room.welcoming.map(headline.hasPrefix) != true else { return what }
        return who
    }

    /// "Jordan came by at 9:42, after your coffee poo, and chucked these in." It may be read days later, and Jordan
    /// needn't be there, so it can't sound as if they are.
    static func came(_ visit: LateVisit, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = visit.came.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: visit.came), to: calendar.startOfDay(for: now)).day ?? 0
        let weekday = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone).weekday(.wide)
        let when = days < 1 ? "at \(time)" : days == 1 ? "yesterday at \(time)" : "on \(visit.came.formatted(weekday)) at \(time)"
        let words = visit.type.one.split(separator: " ").dropFirst()
        let poo = (words.last == "one" ? words.dropLast() + ["poo"] : words).joined(separator: " ")
        return "\(visit.from.name) came by \(when), after your \(poo)" + (visit.things.isEmpty ? "." : ", and chucked \(visit.things.count == 1 ? "this" : "these") in.")
    }

    /// Everybody who came, once they've all been shown: "Jordan chucked in 🍕🧻. Maya came by."
    static func came(_ visits: [LateVisit]) -> String? {
        if visits.count == 1 { return came(visits[0]) }
        var people: [(who: PersonRef, things: [LateVisit.Thing])] = []
        for visit in visits {
            if let index = people.firstIndex(where: { $0.who.id == visit.from.id }) { people[index].things += visit.things } else { people.append((visit.from, visit.things)) }
        }
        let words = people.prefix(3).map { one in
            var emoji: [String] = []
            for thing in one.things {
                let shown = thing.picture == nil ? thing.emoji ?? thing.kind.emoji : "🖼️"
                if !emoji.contains(shown) { emoji.append(shown) }
            }
            return emoji.isEmpty ? "\(one.who.name) came by." : "\(one.who.name) chucked in \(emoji.prefix(4).joined())."
        }
        return words.isEmpty ? nil : (words + (people.count > 3 ? ["\(people.count - 3) more came by."] : [])).joined(separator: " ")
    }

    /// The pal being shown, or everybody who came while there's nobody here to say anything about.
    @MainActor static func whoCame(_ room: PlayRoom) -> String? {
        if let visit = room.visit { return came(visit) }
        return room.others.contains { !$0.asleep } ? nil : came(room.visits)
    }

    /// The numbers that get a party, and what's said.
    static let parties = [3: "It's a thing now!", 7: "A whole week!", 14: "Two weeks! Very regular.", 30: "A month! Doctors love you.", 100: "100! Call the papers!"]

    /// "🔥 12-day streak with Riley!", as the notification says it. Riley needn't be there, so it can't sound as if they are.
    static func fired(_ pals: [Pal]) -> String {
        let words = pals.count == 1 ? "🔥 \(pals[0].streak ?? 0)-day streak with \(pals[0].name)!"
            : "🔥 Streaks: " + pals.prefix(3).map { "\($0.name) \($0.streak ?? 0)" }.joined(separator: ", ") + (pals.count > 3 ? " and \(pals.count - 3) more" : "")
        return [words, pals.lazy.compactMap { parties[$0.streak ?? 0] }.first].compactMap(\.self).joined(separator: " ")
    }

    /// Everybody has gone.
    static func over(_ lastOut: String?, _ people: [PlayPerson] = []) -> String {
        lastOut == nil && !people.isEmpty && !people.contains(where: \.poo) ? falseAlarm : "\(lastOut ?? "Everybody") is done!"
    }

    static let falseAlarm = "False alarm! 🚨"
}
