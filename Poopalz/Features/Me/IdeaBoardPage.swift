import OuroHX
import OuroIdeas
import PoopalzCore
import SwiftUI

/// The page behind "Got an idea?". Everything on it is Ouro UI's; Poopalz gives it his top bar and type.
struct IdeaBoardPage: View {
    let ideas: Ideas

    var body: some View {
        IdeasBoard(ideas)
            .font(.poopalz(.body, weight: .regular))
            .poopalzTopBar(ideas.screen == .board ? "Got an idea?" : "Your idea", pushed: true)
    }
}

/// Under a finished thing: "Your idea" and what you asked for until you leave, or once that it's new. Two lines at most, because a
/// shut Duo has no room under the wheel for Ouro UI's bigger frame. Put it up only as its page comes to the front: behind another
/// tab iOS says it came and went in one go, and it would be gone before you got there.
struct IdeaCaption: View {
    @Environment(AppModel.self) private var model
    let place: IdeaPlace
    /// Without its frame where even that is too tall.
    var isFramed = true

    var body: some View {
        if let landing = model.ideas?.landing, landing.spot == place.rawValue {
            words(landing)
                .font(.poopalz(.footnote, weight: .regular))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, isFramed ? 14 : 0)
                .padding(.vertical, isFramed ? 7 : 0)
                .background(isFramed ? Palette.card : .clear, in: .rect(cornerRadius: 4))
                .overlay { if isFramed { RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.brown, lineWidth: 3) } }
                .accessibilityIdentifier("idea.caption")
                .onAppear { model.captionAppeared() }
                .onDisappear { model.captionDisappeared(from: place) }
        } else {
            IdeasSpotCaption(place.rawValue, model.ideas).accessibilityIdentifier("idea.new")
        }
    }

    private func words(_ landing: Ideas.Landing) -> Text {
        let whose = Text(landing.isYours ? "Your idea" : "You wanted this too").fontWeight(.heavy)
        guard let words = landing.words else { return whose }
        return Text("\(whose): \(words.split(whereSeparator: \.isWhitespace).joined(separator: " "))")
    }
}

/// "Got an idea?" on Me, with a line under it when there's news. Nothing opens by itself.
struct IdeasMeRow: View {
    @Environment(AppModel.self) private var model
    let open: @MainActor () -> Void

    var body: some View {
        if let ideas = model.ideas {
            IdeasRow(ideas, openBoard: open)
                .accessibilityIdentifier("me.ideas")
                .font(.poopalz(.headline))
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
                .background(Palette.card, in: .rect(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
                // An answer takes minutes, so each time you turn to Me, or come back to it, it looks for news.
                .task(id: Look(visit: model.visit, isInFront: model.isInFront)) { if model.isInFront, model.tab == .me { await ideas.refresh() } }
        }
    }

    private struct Look: Equatable { var visit: Int; var isInFront: Bool }
}
