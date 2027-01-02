import OuroHX
import PoopalzCore
import SwiftUI

/// Under the wheel on the iPhone Duo's cover screen: the newest drop from The Toilet in a line, so a glance at the shut
/// phone tells you who has been. Tap it for the whole feed. The room for it is kept, so nothing moves as it loads.
struct CoverStrip: View {
    @Environment(AppModel.self) private var model
    /// Your pals' newest, or yours.
    let item: FeedItem?

    var body: some View {
        ZStack {
            Color.clear.frame(height: 44).accessibilityHidden(true)
            if let item {
                Button { model.tab = .feed } label: {
                    HStack(spacing: 6) {
                        TimeAgo(item.at) { Text("\(item.mine ? "You" : item.from.name) dropped \(item.type.one) · \($0)") }
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.poopalz(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.ouroPress)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows The Toilet")
                .accessibilityIdentifier("cover.newest")
            }
        }
        .task { if model.isInFront { await model.refreshFeed() } }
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
