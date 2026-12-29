import DiagnosticsKit
import Foundation
import Observation
import PoopalzCore

/// What Poopalz tells us about itself, and only us: a few counts, and where the app stopped when it crashed or hung.
/// Neither says who you are or anything about your gut. Off means nothing is kept or sent.
@MainActor @Observable
final class Telemetry {
    private static let offKey = "poopalz.telemetryOff"
    private static let comingBackKey = "poopalz.comingBack"
    private static let unsentKey = "poopalz.unsentCounts"
    private static let onceADayKey = "poopalz.countedOn"

    var isOn: Bool {
        didSet {
            defaults.set(!isOn, forKey: Self.offKey)
            if !isOn { [Self.comingBackKey, Self.unsentKey, Self.onceADayKey].forEach(defaults.removeObject) }
            Task { await reporter.flush() }
        }
    }

    private let api: any PoopalzService
    private let defaults: UserDefaults
    @ObservationIgnored private var reporter: DiagnosticsReporter!

    init(api: any PoopalzService, defaults: UserDefaults, folder: URL) {
        self.api = api
        self.defaults = defaults
        isOn = !defaults.bool(forKey: Self.offKey)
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
        defaults.set((defaults.stringArray(forKey: Self.unsentKey) ?? []) + [event.rawValue], forKey: Self.unsentKey)
        tellUnsent()
    }

    /// Adds one to today's count, unless this phone has today. Days are the server's, in UTC.
    func countOnceADay(_ event: ProductEvent, at now: Date) {
        let day = now.formatted(.iso8601.year().month().day())
        guard isOn, countedOn[event.rawValue] != day else { return }
        countedOn[event.rawValue] = day
        Task {
            do { try await api.count(event, build: "0") } catch { countedOn[event.rawValue] = nil }
        }
    }

    private var countedOn: [String: String] {
        get { defaults.dictionary(forKey: Self.onceADayKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.onceADayKey) }
    }

    private func tell(_ event: ProductEvent) { Task { try? await api.count(event, build: "0") } }

    private func tellUnsent() {
        let unsent = defaults.stringArray(forKey: Self.unsentKey) ?? []
        guard isOn, !unsent.isEmpty else { return }
        defaults.removeObject(forKey: Self.unsentKey)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        Task {
            for name in unsent.suffix(20) {
                do { try await api.count(ProductEvent(rawValue: name), build: build) } catch PoopalzServiceError.unreachable where isOn {
                    defaults.set((defaults.stringArray(forKey: Self.unsentKey) ?? []) + [name], forKey: Self.unsentKey)
                } catch {}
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
