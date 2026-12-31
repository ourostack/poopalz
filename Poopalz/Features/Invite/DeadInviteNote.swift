import OuroHX
import SwiftUI

/// Says the invite you opened won't work, in the words poopalz.com uses (sites/com/src/invite-words.js). It sits in the
/// page, so nothing pops up when an invite kept from last time turns out dead.
struct DeadInviteNote: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        OuroBanner("This invite has gone down the drain",
                   description: "The link is old or was changed. Ask your pal to send you a fresh one from the app.",
                   tone: .warning,
                   onDismiss: { withOuroAnimation(.layout, reduceMotion: reduceMotion) { model.closeDeadInvite() } }) { EmptyView() }
    }
}
