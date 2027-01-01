import Foundation

extension Handle {
    /// A first guess from a name in any alphabet, or an empty string when the name has nothing to use.
    public static func suggestion(from name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        return suggestion(fromLatin: latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin)
    }
}
