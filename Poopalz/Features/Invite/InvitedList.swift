import OuroHX
import PoopalzCore
import SwiftUI

/// Everyone you've invited, where they're at, and a nudge for the ones still to come. First run and My Pals both show it.
struct InvitedList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    var startIndex = 0
    /// Kept, as Messages needs it to close: a fold with a nudge open would otherwise let go of it.
    @OuroKeptState private var texter = InviteTexter()

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.inviteList.enumerated()), id: \.element.id) { index, person in
                // Only a sent one says when; the others just look again each minute.
                TimeAgo(person.sentAt) { _ in
                    PalRow(index: startIndex + index, title: person.name, subtitle: words(person.status)) {
                        if person.status != .pals {
                            let ready = model.canNudge(person)
                            OuroButton(ready ? "Nudge" : "Nudged", variant: .soft, shape: .pill) { texter.nudge(person, model) }
                                .disabled(!ready)
                                .accessibilityLabel(ready ? "Nudge \(person.name)" : "Nudged \(person.name). You can nudge again tomorrow.")
                                .accessibilityIdentifier("invited.nudge")
                        }
                        if let invite = person.invite {
                            RowMenu(name: person.name, id: "invited.more") {
                                Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive) { takeBack(invite) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func words(_ status: AppModel.Invited.Status) -> String {
        switch status {
        case .sent(let at): "Invite sent \(timeAgo(at))"
        case .opened: "Opened your invite"
        case .here: "On Poopalz, hasn't said yes yet"
        case .pals: "Said yes. You're pals 🙌"
        }
    }

    private func takeBack(_ invite: Invite) {
        Task {
            do { try await model.cancelInvite(invite.code) } catch { toast(error.localizedDescription, tone: .destructive) }
        }
    }
}

private extension AppModel.Invited {
    var sentAt: Date { if case .sent(let at) = status { at } else { .now } }
}
