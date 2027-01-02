/// Everything Poopalz counts. The server adds one to today's total, so it never learns who did it.
public struct ProductEvent: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let signupDone = Self(rawValue: "signup_done")
    public static let inviteSent = Self(rawValue: "invite_sent")
    public static let inviteAccepted = Self(rawValue: "invite_accepted")
    public static let dropLogged = Self(rawValue: "drop_logged")

    /// Something you did, whether it worked and roughly how long it took, such as `did.drop-log.worked.under_1s`.
    public static func did(_ action: String, _ outcome: String, ms: Int) -> Self {
        let took = switch ms {
        case ..<300: "under_300ms"
        case ..<1_000: "under_1s"
        case ..<3_000: "under_3s"
        case ..<10_000: "under_10s"
        default: "longer"
        }
        return Self(rawValue: "did.\(action).\(outcome).\(took)")
    }

    // From opening the app to sending one.
    public static let opened = Self(rawValue: "opened")

    // "How'd it go?", closed with something in it or empty.
    public static let detailsSaved = Self(rawValue: "details_saved")
    public static let detailsSkipped = Self(rawValue: "details_skipped")

    public static let badgeEarned = Self(rawValue: "badge_earned")
    public static let keptPicture = Self(rawValue: "kept_picture")
    public static let sawReview = Self(rawValue: "saw_review")
    public static let reactedFromPush = Self(rawValue: "reacted_from_push")

    // In a loo, each once a visit.
    public static let pushTapped = Self(rawValue: "push_tapped")
    public static let cameIn = Self(rawValue: "came_in")
    /// A push that didn't get you in: they'd gone, or no line would open.
    public static let cameTooLate = Self(rawValue: "came_too_late")
    public static let couldntComeIn = Self(rawValue: "couldnt_come_in")
    public static let bargedIn = Self(rawValue: "barged_in")
    public static let hadCompany = Self(rawValue: "had_company")
    public static let chucked = Self(rawValue: "chucked")
    public static let poured = Self(rawValue: "poured")
    public static let flung = Self(rawValue: "flung")
    public static let reacted = Self(rawValue: "reacted")
    public static let streakUp = Self(rawValue: "streak_up")
    public static let gotOneIn = Self(rawValue: "got_one_in")
    public static let splatted = Self(rawValue: "splatted")
    public static let neverConnected = Self(rawValue: "never_connected")
    public static let neverGotBack = Self(rawValue: "never_got_back")
}
