import OuroHX
import OuroIdeas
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
