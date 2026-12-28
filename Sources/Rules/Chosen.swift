#if LEAN
import FoundationEssentials
#else
import Foundation
#endif

/// What somebody picked to react with or throw: any emoji, or a picture of theirs, which is 👀 to whoever can't see it.
public struct Chosen: Sendable, Hashable, ExpressibleByStringLiteral {
    public var emoji: String
    /// The API's name for the picture (``PoopalzService/picture(id:)``).
    public var picture: String?

    public init(_ emoji: String) { self.emoji = emoji }
    public init(stringLiteral emoji: String) { self.emoji = emoji }
    public init(picture: String) { (emoji, self.picture) = ("👀", picture) }
    /// `emoji`, unless there's a picture of it.
    public init(_ emoji: String, picture: String?) { (self.emoji, self.picture) = (emoji, picture) }
}
