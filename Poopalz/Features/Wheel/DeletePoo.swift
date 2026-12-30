import OuroHX
import PoopalzCore
import SwiftUI

/// "Delete this poo?", asked about one of yours from its page, your log or The Toilet.
struct DeletePooQuestion: Equatable {
    var isUp = false
    private(set) var entry: UUID?
    private(set) var drop: String?
    /// Set when it's asked. The poo is gone before the question has finished closing.
    private(set) var whatGoes = ""

    @MainActor mutating func ask(aboutEntry id: UUID, in model: AppModel) {
        self = Self(isUp: true, entry: id, whatGoes: Self.whatGoes(with: model.log.entries.first { $0.id == id }))
    }

    @MainActor mutating func ask(aboutDrop id: String, in model: AppModel) {
        self = Self(isUp: true, drop: id, whatGoes: Self.whatGoes(with: model.logEntry(ofDrop: id)))
    }

    /// Without an entry, it's one in The Toilet that isn't in your log.
    static func whatGoes(with entry: GutLogEntry?) -> String {
        let sent = entry == nil || entry?.dropID != nil
        return [
            entry == nil ? "It goes from The Toilet and your pals' feeds, reactions and all."
                : sent ? "It goes from your log and your pals' feeds, reactions and all." : "It goes from your log, on all your phones.",
            entry?.earned.isEmpty == false ? "The badge it earned goes too." : nil,
            sent ? "A notification they already got stays on their phone." : nil,
        ].compactMap(\.self).joined(separator: " ")
    }
}

extension View {
    func deletePooDialog(_ question: Binding<DeletePooQuestion>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(DeletePooDialog(question: question, onDelete: onDelete))
    }

    /// Slides a row aside to a red Delete, which asks first. Nil for a row that isn't yours to delete.
    /// Before iOS 27 only a `List` can slide, so there it's in the row's menu: `SlideToDelete.isInMenu`.
    func slideToDelete(_ ask: (() -> Void)?) -> some View { modifier(SlideToDelete(ask: ask)) }

    /// Goes around the scroll view of rows that slide, so only one is open at a time and a scroll shuts it.
    @ViewBuilder func rowsSlide() -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { swipeActionsContainer() } else { self }
        #else
        self
        #endif
    }
}

private struct DeletePooDialog: ViewModifier {
    @Binding var question: DeletePooQuestion
    let onDelete: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast

    func body(content: Content) -> some View {
        content.ouroConfirmDialog("Delete this poo?", isPresented: $question.isUp, description: question.whatGoes, confirmLabel: "Delete poo", tone: .destructive) {
            if let entry = question.entry { model.deletePoo(entry) } else if let drop = question.drop { model.deletePoo(drop: drop) }
            await model.logSaved()
            if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) }
            onDelete()
        }
    }
}

struct SlideToDelete: ViewModifier {
    let ask: (() -> Void)?

    static var isInMenu: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { return false }
        #endif
        return true
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27, *), let ask {
            content.swipeActions {
                // Not the destructive role: that takes the row away at once, before you've answered.
                // Labelled, because iOS 27.1 otherwise reads the picture and the word: "Delete, Delete".
                Button("Delete", systemImage: "trash", action: ask).tint(.red).accessibilityLabel("Delete")
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
