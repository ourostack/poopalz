/// Whether a notification would drop down over another app. They can be allowed and still only wait in the list.
public enum PingsDropDown: String, Sendable {
    case shows, neverAsked, off, noBanners, inSummary

    /// Whether first run ends on a page that offers to set up "pooping?". Only for an account just made, and only where a
    /// ready-made shortcut brings its automation along. Pings have to work or be there to ask for: anything else means a trip to
    /// the phone's own settings, which first run doesn't send anybody on.
    public func offersPooping(isNew: Bool, hasReadyMade: Bool) -> Bool {
        guard isNew, hasReadyMade else { return false }
        return switch self {
        case .shows, .neverAsked: true
        case .off, .noBanners, .inSummary: false
        }
    }
}
