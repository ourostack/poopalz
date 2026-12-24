import OuroHX
import PoopalzCore
import SwiftUI

/// A pal's live screen, from a tap on their push. Mess about, say "me too", or go.
struct VisitView: View {
    let room: PlayRoom
    /// What your pals were told, once you've said "me too".
    let told: String?
    let onMeToo: () -> Void
    let onDone: () -> Void

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "visit.title") { sideBySide in
            let buttons = sideBySide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            buttons {
                if told == nil {
                    OuroButton("Me too!", size: sideBySide ? .md : .lg, shape: .pill, fullWidth: true, action: onMeToo)
                        .accessibilityIdentifier("visit.meToo")
                }
                OuroButton("Done", variant: .plain, fullWidth: true, action: onDone)
                    .accessibilityIdentifier("visit.done")
            }
        }
    }

    private var title: String {
        if room.isOver { return "\(room.hostName) is done!" }
        if let synced = room.synced { return "Poop synced! \(room.kind.emoji)\(synced.kind.emoji)" }
        return "\(room.hostName) is in there! \(room.kind.emoji)"
    }

    private var message: String {
        if let told { return told }
        let others = room.people.filter { $0.seat != 0 }
        return room.isOver || others.isEmpty ? "" : PlayWords.here(others)
    }
}

enum PlayWords {
    /// Who's here, by name where they're your pal: "Jordan is here!", "Jordan and somebody are here!".
    static func here(_ people: [PlayPerson]) -> String {
        let names = people.compactMap(\.name)
        let strangers = people.count - names.count
        let all = names + (strangers == 0 ? [] : [strangers == 1 ? "somebody" : "\(strangers) others"])
        let words = all.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return "\(words.prefix(1).uppercased())\(words.dropFirst()) \(people.count == 1 ? "is" : "are") here!"
    }
}

/// "Me too": tap your kind, and every pal of yours is told. That's all there is to it.
struct MeTooSheet: View {
    let palCount: Int
    let sending: Bool
    let onPick: (PooType) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(palCount == 1 ? "Tell your pal" : "Tell all your pals")
                    .font(.poopalz(.title2, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 24)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                    ForEach(PooType.allCases) { kind in
                        Button { onPick(kind) } label: {
                            VStack(spacing: 4) {
                                Text(kind.emoji).font(.system(size: 36)).accessibilityHidden(true)
                                Text(kind.name)
                                    .font(.poopalz(.footnote, weight: .bold))
                                    .foregroundStyle(Palette.cocoa)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .background(Palette.card, in: .rect(cornerRadius: 18, style: .continuous))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.ouroPress)
                        .accessibilityIdentifier("meToo.\(kind.rawValue)")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .disabled(sending)
        .opacity(sending ? 0.5 : 1)
    }
}
