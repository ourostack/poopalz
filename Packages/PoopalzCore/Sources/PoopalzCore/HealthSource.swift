import Foundation

/// Where the app's health facts come from. Every health sentence on screen links to one of these; poopalz.org/sources
/// lists the same ones.
public enum HealthSource: CaseIterable, Sendable, Hashable {
    case bristol, bleeding, constipation, diarrhea, paleStool, warningSigns, screening

    public var title: String {
        switch self {
        case .bristol: "Lewis and Heaton, 1997: the Bristol stool form scale"
        case .bleeding: "NIDDK: symptoms and causes of GI bleeding"
        case .constipation: "NIDDK: symptoms and causes of constipation"
        case .diarrhea: "NIDDK: symptoms and causes of diarrhea"
        case .paleStool: "MedlinePlus: pale or clay-colored stools"
        case .warningSigns: "American Cancer Society: signs of colorectal cancer"
        case .screening: "USPSTF: colorectal cancer screening"
        }
    }

    public var url: URL {
        switch self {
        case .bristol: URL(string: "https://pubmed.ncbi.nlm.nih.gov/9299672/")!
        case .bleeding: URL(string: "https://www.niddk.nih.gov/health-information/digestive-diseases/gastrointestinal-bleeding/symptoms-causes")!
        case .constipation: URL(string: "https://www.niddk.nih.gov/health-information/digestive-diseases/constipation/symptoms-causes")!
        case .diarrhea: URL(string: "https://www.niddk.nih.gov/health-information/digestive-diseases/diarrhea/symptoms-causes")!
        case .paleStool: URL(string: "https://medlineplus.gov/ency/article/003129.htm")!
        case .warningSigns: URL(string: "https://www.cancer.org/cancer/types/colon-rectal-cancer/detection-diagnosis-staging/signs-and-symptoms.html")!
        case .screening: URL(string: "https://www.uspreventiveservicestaskforce.org/uspstf/recommendation/colorectal-cancer-screening")!
        }
    }
}

extension RedFlag {
    /// The source behind the nudge.
    public var source: HealthSource {
        switch self {
        case .noticed(.pale): .paleStool
        case .noticed: .bleeding
        case .persistentChange: .warningSigns
        }
    }
}
