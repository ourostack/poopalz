import OuroHX
import PoopalzCore
import SwiftUI

/// Everybody in the loo, in a row, just you to start with: what each one dropped (or 👀) in a ring of their colour. A face hops when its owner
/// throws something. Tap one to block or report them.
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

    private var circle: some View {
        let hue = hues[person.hue % hues.count]
        return ChosenView(chosen: Chosen(PlayWords.emoji(person), picture: person.picture), side: side * 0.72)
            .font(.system(size: side * 0.52))
            .frame(width: side, height: side)
            .background(hue.opacity(0.2), in: .circle)
            .background(Palette.card, in: .circle)
            .opacity(person.asleep ? 0.5 : 1)
            .overlay {
                Circle().strokeBorder(hue, lineWidth: justHopped && reduceMotion ? 6 : 3)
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
        return "\(words.prefix(1).uppercased())\(words.dropFirst()) \(people.count == 1 ? "is" : "are") here!"
    }

    /// The whole row, for VoiceOver.
    static func row(_ people: [PlayPerson], you: Int) -> String {
        "Here: " + list(people.filter { $0.seat != you }, after: ["you"]) { one in
            (one.name ?? "") + (isBrewing(one) ? ", with one brewing" : one.kind.map { ", having a \($0.name.lowercased()) one" } ?? "") + (one.asleep ? ", asleep" : "")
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

    /// What it says the rest of the time, or nil when it's just you.
    static func now(_ people: [PlayPerson], you: Int) -> String? {
        let awake = people.filter { !$0.asleep }
        // Somebody else's phone is in their pocket, but it's still their loo.
        let pooping = awake.contains(where: \.poo) ? awake.filter(\.poo) : people.filter(\.poo)
        let watching = awake.filter { !$0.poo }.count
        if pooping.count == 1, let one = pooping.first {
            return one.seat == you ? nil : "\(name(one)) is in there! \(emoji(one))"
        }
        if pooping.count == 2, watching == 0 { return synced(pooping) }
        if pooping.isEmpty { return people.first(where: isBrewing).map { $0.seat == you ? "Something's brewing… 🚨" : "\(name($0)) has one brewing 🚨" } }
        return "\(pooping.count) pooping" + (watching == 0 ? "" : ", \(watching) watching")
    }

    /// "Nina and Dana left you these".
    static func left(_ names: [String]) -> String {
        let each = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let words = each.count > 3 ? Array(each.prefix(2)) + ["\(each.count - 2) others"] : each
        return words.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) + " left you " + (names.count == 1 ? "this" : "these")
    }

    /// The numbers that get a party, and what's said.
    static let parties = [3: "It's a thing now!", 7: "A whole week!", 14: "Two weeks! Very regular.", 30: "A month! Doctors love you.", 100: "100! Call the papers!"]

    /// "You + Riley 🔥 12".
    static func fired(_ pals: [Pal]) -> String {
        let words = pals.count == 1 ? "You + \(pals[0].name) 🔥 \(pals[0].streak ?? 0)"
            : "🔥 " + pals.prefix(3).map { "\($0.name) \($0.streak ?? 0)" }.joined(separator: ", ") + (pals.count > 3 ? " and \(pals.count - 3) more" : "")
        return [words, pals.lazy.compactMap { parties[$0.streak ?? 0] }.first].compactMap(\.self).joined(separator: " ")
    }

    /// Everybody has gone.
    static func over(_ lastOut: String?, _ people: [PlayPerson] = []) -> String {
        lastOut == nil && !people.isEmpty && !people.contains(where: \.poo) ? falseAlarm : "\(lastOut ?? "Everybody") is done!"
    }

    static let falseAlarm = "False alarm! 🚨"
}
