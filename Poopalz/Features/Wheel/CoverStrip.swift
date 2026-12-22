import OuroHX
import PoopalzCore
import SwiftUI

/// Under the wheel on the iPhone Duo's cover screen: the newest drop from The Toilet, so a glance at the shut phone
/// tells you who has been. Folding the phone shut just after a drop says "Lid down" for a moment first. Until the
/// phone has been opened once with Poopalz on screen, a line below says what is inside.
struct CoverStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(LidMemory.self) private var memory
    @State private var now = Date()

    private static let cream = Color(hex: 0xFCF5EB)

    var body: some View {
        let note = CoverNote.resolve(newest: model.feed.first, loaded: model.feedLoaded, lastDrop: model.log.entries.last?.at,
                                     shut: memory.lid.shutAt, now: now)
        VStack(spacing: 10) {
            switch note {
            case .loading:
                EmptyView()
            case .quiet:
                Text("All quiet in The Toilet. Go first?")
                    .font(.poopalz(.subheadline, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("cover.quiet")
            case .lidDown:
                Label("Lid down. Nicely done.", systemImage: "checkmark.circle.fill")
                    .font(.poopalz(.headline, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Palette.card, in: .rect(cornerRadius: 18, style: .continuous))
                    .accessibilityIdentifier("cover.lidDown")
            case .drop(let item):
                newest(item)
            }
            if !memory.lid.opened {
                Text("Lift the lid: wheel and feed, side by side.")
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("cover.hint")
            }
        }
        .animation(.smooth, value: note)
        .task { await model.refreshFeed() }
        .task(id: memory.lid.shutAt) {
            now = .now
            try? await Task.sleep(for: .seconds(CoverNote.lidDownStay))
            now = .now
        }
    }

    /// The feed's top row, small: tap it for the whole feed.
    private func newest(_ item: FeedItem) -> some View {
        Button {
            model.tab = .feed
        } label: {
            HStack(spacing: 12) {
                Text(item.type.emoji)
                    .font(.system(size: 26))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.2), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.mine ? "You" : item.from.name)
                        .font(.poopalz(.headline, weight: .heavy))
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("dropped a \(item.type.name.lowercased()) one · \(item.at, format: .relative(presentation: .named))")
                        .font(.poopalz(.footnote, weight: .medium))
                        .opacity(0.92)
                        .multilineTextAlignment(.leading)
                }
                .onRowColour()
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Self.cream.opacity(0.9))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.row(0), in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.ouroPress)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows The Toilet")
        .accessibilityIdentifier("cover.newest")
    }
}

/// Keeps the ``Lid`` for the views, and remembers across launches that the phone has been opened.
@Observable @MainActor final class LidMemory {
    private static let key = "poopalz.lidOpened"
    private let defaults: UserDefaults
    private(set) var lid: Lid

    init(defaults: UserDefaults) {
        self.defaults = defaults
        lid = Lid(opened: defaults.bool(forKey: Self.key))
    }

    /// The memory for this launch. A launch on the stand-in API keeps it with that API's other settings, which
    /// `-PoopalzReset` clears, so each UI test starts with a lid that has never been opened.
    static func live(config: AppConfig = .current()) -> LidMemory {
        LidMemory(defaults: config.fakeAPI ? UserDefaults(suiteName: "poopalz.fake") ?? .standard : .standard)
    }

    func moved(from old: Stage, to new: Stage) {
        lid.moved(from: old, to: new, at: .now)
        if lid.opened, !defaults.bool(forKey: Self.key) { defaults.set(true, forKey: Self.key) }
    }
}
