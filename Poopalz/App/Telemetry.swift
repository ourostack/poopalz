import DiagnosticsKit
import Foundation
import Observation
import OuroHX
import PoopalzCore

/// What Poopalz tells us about itself: a few counts, and where the app stopped when it crashed or hung. Our server passes some of
/// the counts on to PostHog as each day's totals, only once somebody here has been told so (`told`).
/// Neither says who you are or anything about your gut. Off means nothing is kept or sent.
@MainActor @Observable
final class Telemetry {
    private static let offKey = "poopalz.telemetryOff"
    private static let comingBackKey = "poopalz.comingBack"
    private static let unsentKey = "poopalz.unsentCounts"
    private static let onceADayKey = "poopalz.countedOn"
    private static let toldKey = "poopalz.toldAboutPostHog"

    var isOn: Bool {
        didSet {
            defaults.set(!isOn, forKey: Self.offKey)
            if !isOn { [Self.comingBackKey, Self.unsentKey, Self.onceADayKey, PoopingLines.askedKey].forEach(defaults.removeObject) }
            Task { await reporter.flush() }
        }
    }

    /// Whether whoever is here knows that PostHog adds our totals up. Until then this phone's counts stay out of them.
    private(set) var told: Bool { didSet { defaults.set(told, forKey: Self.toldKey) } }

    /// They answered the card, or made their account with the privacy page in front of them.
    func wasTold() { told = true }

    /// Somebody else may be next.
    func forgetTold() { told = false }

    private let api: any PoopalzService
    private let defaults: UserDefaults
    @ObservationIgnored private var reporter: DiagnosticsReporter!

    init(api: any PoopalzService, defaults: UserDefaults, folder: URL) {
        self.api = api
        self.defaults = defaults
        isOn = !defaults.bool(forKey: Self.offKey)
        told = defaults.bool(forKey: Self.toldKey)
        reporter = DiagnosticsReporter(
            queue: DiagnosticsQueue(fileURL: folder.appendingPathComponent("diagnostics.json")),
            environment: AppConfig.apnsEnvironment,
            isEnabled: { [weak self] in self?.isOn ?? false },
            send: { report in
                guard let body = try? JSONEncoder().encode(report) else { return .rejected }
                return await api.sendDiagnostic(body).map(DiagnosticsSendOutcome.init(status:)) ?? .retryLater
            }
        )
    }

    func start() { reporter.start() }

    /// Adds one to today's count. A count lost while offline stays lost, except of the line failing, which waits for the
    /// app to be opened again. Only those say which version it was: one that only one person still uses would say who.
    func count(_ event: ProductEvent) {
        guard isOn else { return }
        guard [.neverConnected, .neverGotBack, .couldntComeIn].contains(event) else { return tell(event) }
        keep([event])
        tellUnsent()
    }

    /// Something you did ended. It waits for the server, as what fails offline would be missed the most.
    func did(_ report: OuroActionReport) {
        keep([.did(report.action, report.outcome.rawValue, ms: report.ms)])
        tellUnsent()
    }

    /// Keeps these for the next time somebody opens the app.
    func keep(_ events: [ProductEvent]) {
        if isOn { unsent = (unsent + events.map(\.rawValue)).suffix(100) }
    }

    /// Adds one to today's count, unless this phone has today. Days are the server's, in UTC.
    func countOnceADay(_ event: ProductEvent, at now: Date) {
        let day = now.formatted(.iso8601.year().month().day())
        guard isOn, countedOn[event.rawValue] != day else { return }
        countedOn[event.rawValue] = day
        Task {
            do { try await api.count(event, build: "0", told: told) } catch { countedOn[event.rawValue] = nil }
        }
    }

    private var countedOn: [String: String] {
        get { defaults.dictionary(forKey: Self.onceADayKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.onceADayKey) }
    }

    private func tell(_ event: ProductEvent) {
        let told = told
        Task { try? await api.count(event, build: "0", told: told) }
    }

    func sendKept() { tellUnsent() }

    private var unsent: [String] {
        get { defaults.stringArray(forKey: Self.unsentKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.unsentKey) }
    }
    @ObservationIgnored private var isTelling = false

    /// One at a time, and each stays until the server has answered. None of what waits here is for PostHog, so it never says `told`.
    private func tellUnsent() {
        guard isOn, !isTelling, !unsent.isEmpty else { return }
        isTelling = true
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        Task {
            defer { isTelling = false }
            while isOn, let name = unsent.first {
                do { try await api.count(ProductEvent(rawValue: name), build: name.hasPrefix("try.") || name.hasPrefix("did.") ? "0" : build, told: false) }
                catch PoopalzServiceError.unreachable { return }
                catch PoopalzServiceError.api(let status, _, _) where status == 429 || status >= 500 { return }
                catch {}
                if unsent.first == name { unsent.removeFirst() }
            }
        }
    }

    /// The app or a toy was used, and maybe not for the first time. Coming back is told between ten minutes and ten hours
    /// later, whenever the app is next open.
    func used(_ toy: Toy) {
        guard isOn else { return }
        if toy == .app { tellUnsent() }
        let saved = defaults.data(forKey: Self.comingBackKey)
        var comingBack = saved.flatMap { try? JSONDecoder().decode(ComingBack.self, from: $0) } ?? ComingBack()
        comingBack.used(toy, at: .now, wait: .random(in: 600...36_000))
        let due = comingBack.due(at: .now)
        defaults.set(try? JSONEncoder().encode(comingBack), forKey: Self.comingBackKey)
        due.forEach(tell)
    }
}
