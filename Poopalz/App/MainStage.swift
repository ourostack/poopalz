import OuroHX
import PoopalzCore
import SwiftUI

/// The signed-in app, laid out for the way the phone is held: the four tabs on an ordinary iPhone and on the Duo's
/// cover screen, two pages around the fold when the Duo is open.
struct MainStage: View {
    @Environment(AppModel.self) private var model
    @State private var pick = WheelPick()
    @State private var lid = LidMemory.live()
    @State private var show = ShowStage.live()
    @Environment(\.ouroToast) private var toast

    var body: some View {
        FoldStage { stage, hinge in
            Group {
                switch stage {
                case .phone, .cover:
                    MainTabs()
                case .book(let split):
                    BookSpread(split: split, bend: hinge.bend)
                case .tall(let split, _):
                    TallSpread(split: split, bend: hinge.bend)
                }
            }
            .onChange(of: stage, initial: true) { old, new in lid.moved(from: old, to: new) }
        }
        .onChange(of: model.lastLines, initial: true) { pick.sent(model.lastLines) }
        .onChange(of: model.poopingRun, initial: true) { _, run in
            guard let run, !model.poopingPageIsUp else { return }
            toast(run.words, tone: run == .worked ? .success : .warning)
            model.saidPoopingRun()
        }
        .environment(pick)
        .environment(lid)
        .environment(show)
    }
}

/// What the middle of the wheel is about to send: a kind, to whom, and what it says. It lives above the layouts, so opening
/// or shutting the Duo keeps it.
@Observable @MainActor final class WheelPick {
    var type: PooType = .goodOl
    /// The pals you've picked. Nobody in here means all of them, which is where each new one starts.
    var chosen: Set<String> = []
    /// Which of our lines they'll get, unless you've written your own.
    private var line = WheelPick.anyLine
    /// How many times you've asked for another.
    var rolls = 0
    /// What you last sent for each kind. The card starts at another, and 🎲 still gets to it.
    private var last: [String: Int] = [:]
    /// The one on the card is going. It keeps its line until `startAgain`, so you never see it change.
    var isSending = false
    var words = ""
    var isWriting = false

    private func few(of pals: [Pal]) -> [Pal] { pals.filter { chosen.contains($0.id) } }

    func audience(of pals: [Pal]) -> Audience {
        chosen.isEmpty ? .all : .pals(few(of: pals).map(\.id))
    }

    /// You've no pals, or the ones you picked have gone. That never turns into everybody: only you can.
    func isNobody(_ model: AppModel) -> Bool { model.isAlone || audience(of: model.pals) == .pals([]) }

    /// Tapped in the list. Unpicking the last one is all of them again.
    func toggle(_ pal: Pal, of pals: [Pal]) { chosen = Set(few(of: pals).map(\.id)).symmetricDifference([pal.id]) }

    /// Such as "all 3 pals".
    private func them(_ model: AppModel) -> String {
        let few = few(of: model.pals)
        if !few.isEmpty { return few.names }
        return switch model.pals.count {
        case 0: "all your pals"
        case 1: model.pals.names
        default: "all \(model.pals.count) pals"
        }
    }

    /// Such as "To all 3 pals".
    func who(_ model: AppModel) -> String {
        if model.isAlone { return "No pals yet. It still goes in your log." }
        return isNobody(model) ? "To nobody. It still goes in your log." : "To \(them(model))"
    }

    /// What "One brewing?" does, on its button: "Warn Felix", "Warn them" or, with nobody to tell, "Log it".
    func warns(_ model: AppModel) -> String {
        if isNobody(model) { return "Log it" }
        let few = few(of: model.pals), told = few.isEmpty ? model.pals : few
        return told.count == 1 ? "Warn \(ShowStage.short(told[0].name))" : "Warn them"
    }

    /// What VoiceOver adds to "One brewing?". A 🚨 has lines of its own, so one of ours on the card isn't what they get. Your own words are.
    func brewing(_ model: AppModel) -> String {
        if isNobody(model) { return "Goes in your log right away. Nobody is told." }
        let warning = says(for: .warning).words == nil ? "a poo warning instead" : "a poo warning with your words"
        return "Sends \(them(model)) \(warning), \(model.offline ? "once you're back online" : "right away")"
    }

    /// Which of our lines the card shows for a kind.
    func number(for type: PooType) -> Int {
        let count = max(1, Says.count(for: type)), first = line % count
        return (first + (first == last[type.rawValue] && !Self.isFixed ? 1 : 0) + rolls) % count
    }

    func says(for type: PooType) -> Says {
        let own = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return Says(line: number(for: type), words: own.isEmpty ? nil : own)
    }

    /// One went by any way: this card, "Me too!", "It's happening!" or Siri.
    func sent(_ last: [String: Int]) { if !isSending { self.last = last } }

    /// Once it's sent, the next one starts at all your pals, with another line.
    func startAgain(after last: [String: Int] = [:]) { (chosen, words, line, rolls, self.last, isSending) = ([], "", Self.anyLine, 0, last, false) }

    /// `-PoopalzLine 0` starts every poo at that line, so a page saved by a test says the same each time.
    private static var anyLine: Int { isFixed ? UserDefaults.standard.integer(forKey: "PoopalzLine") : .random(in: 0..<100) }
    private static var isFixed: Bool { UserDefaults.standard.object(forKey: "PoopalzLine") != nil }
}

/// Open wide: the wheel (or Pals) on the left page and the feed on the right, with the fold between them. Me is a
/// spread of its own: your log on the left, your counts and Gut Report on the right, and no feed, so the private log
/// never sits beside anything shared.
struct BookSpread: View {
    @Environment(AppModel.self) private var model
    let split: OuroFoldSplit
    let bend: Double

    var body: some View {
        HStack(spacing: 0) {
            TurningPage(book: true)
                .frame(width: split.first.width)
            Spine(direction: .upright, bend: bend)
                .frame(width: split.fold.width)
            Group {
                if model.tab == .me { MeView(besideTheLog: true) } else { FeedView() }
            }
            .frame(width: split.second.width)
        }
    }
}

/// Open tall: the feed above the fold and the wheel (or Pals, or Me) below it, where your thumbs are. Stood on a table,
/// the wheel lies flat like a board-game spinner and the feed stands up facing you.
///
/// The keyboard takes up nearly all of the lower half. So while you write your own words the page rests above the fold, over
/// the feed, with the keyboard below it like a laptop's.
struct TallSpread: View {
    @Environment(AppModel.self) private var model
    @Environment(WheelPick.self) private var pick
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: OuroFoldSplit
    let bend: Double

    var body: some View {
        // Turning to Pals or Me leaves the box, which is there again when you come back, unless your last pal has gone.
        let isWriting = pick.isWriting && !model.isAlone && (model.tab == .wheel || model.tab == .feed)
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                FeedView()
                    .frame(height: split.first.height)
                    .accessibilityHidden(isWriting)
                Spine(direction: .across, bend: bend)
                    .frame(height: split.fold.height)
            }
            TurningPage()
                .frame(height: isWriting ? split.first.height : split.second.height)
                .padding(.top, isWriting ? 0 : split.second.minY)
        }
        .animation(reduceMotion ? nil : .smooth, value: isWriting)
    }
}

/// The page the page buttons turn: Drop, Pals or Me. The feed has its own page beside it, so the Feed tab shows Drop.
struct TurningPage: View {
    @Environment(AppModel.self) private var model
    /// In a book, Me's page is the log and Me itself is the facing page.
    var book = false

    init(book: Bool = false) {
        self.book = book
    }

    var body: some View {
        // The buttons sit under the page in a plain stack, not in a safe-area inset: a NavigationStack given an inset
        // shrank by less than the buttons' height, and the wheel ran under them.
        VStack(spacing: 0) {
            Group {
                switch model.tab {
                case .wheel, .feed: WheelScreen()
                case .pals: PalsView()
                case .me: if book { LogPage() } else { MeView() }
                }
            }
            .frame(maxHeight: .infinity)
            PageButtons()
        }
    }
}

/// Drop, Pals and Me, along the bottom of one page. The open Duo has no tab bar: iOS floats it in the middle of the
/// screen, on the fold.
struct PageButtons: View {
    @Environment(AppModel.self) private var model

    private struct Page: Identifiable {
        let tab: AppModel.Tab
        let label: String
        let symbol: String
        var id: AppModel.Tab { tab }
    }

    private static let pages = [
        Page(tab: .wheel, label: "Drop", symbol: "circle.circle"),
        Page(tab: .pals, label: "Pals", symbol: "person.2"),
        Page(tab: .me, label: "Me", symbol: "person.crop.circle"),
    ]

    private static let cream = Color(hex: 0xFCF5EB)
    private static let fade: CGFloat = 20

    var body: some View {
        let current: AppModel.Tab = model.tab == .feed ? .wheel : model.tab
        HStack(spacing: 8) {
            ForEach(Self.pages) { page in
                let selected = page.tab == current
                Button {
                    model.tab = page.tab
                } label: {
                    Label(page.label, systemImage: page.symbol)
                        .font(.poopalz(.subheadline, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? Palette.brown : Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? Self.cream : .clear, in: .rect(cornerRadius: 14, style: .continuous))
                        .contentShape(.rect)
                }
                .buttonStyle(.ouroPress)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("page.\(page.tab.rawValue)")
                .accessibilityShowsLargeContentViewer {
                    Label(page.label, systemImage: page.symbol)
                }
            }
        }
        // Like a tab bar, the buttons stop growing at the first accessibility size; a long press shows them large.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Palette.brown)
        // The page fades into its own colour just above the bar. On the bare page the fade can't be seen; a brown
        // button that has scrolled half way beneath the bar fades out instead of sitting on the bar like a lump.
        .overlay(alignment: .top) {
            LinearGradient(colors: [Palette.cream.opacity(0), Palette.cream], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
                .alignmentGuide(.top) { $0[.bottom] }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pages")
    }
}
