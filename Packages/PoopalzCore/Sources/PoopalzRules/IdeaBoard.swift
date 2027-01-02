/// What Poopalz tells Ouro UI's idea board about itself, on every platform.
public enum IdeaBoard {
    public static let app = "Poopalz"
    public static let questions = ["is there a poo missing from the wheel?", "what do you wish your pals could see?", "what bugs you every single time?",
                                   "what would make you laugh on the loo?", "what do you keep looking for and not finding?"]
    /// The companies whose AI reads an idea.
    public static let readBy = ["Cloudflare"]
}

/// Where in Poopalz a finished idea can open, by the name our service knows the place by. "Show me" on the board goes there, and
/// an `IdeaCaption` under the thing says "Your idea", or once "New: more outfits". For something new, add its place here, say in
/// `AppModel.show(_:)` and the shared `Ideas` page how to get there, and put the caption under it as the wheel does.
public enum IdeaPlace: String, CaseIterable, Sendable {
    case wheel
}
