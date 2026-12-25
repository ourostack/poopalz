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

    var isOn: Bool {
        didSet {
            defaults.set(!isOn, forKey: Self.offKey)
            if !isOn { defaults.removeObject(forKey: Self.comingBackKey) }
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

    /// Adds one to today's count. A count lost while offline stays lost.
    func count(_ event: ProductEvent) {
        guard isOn else { return }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        Task { try? await api.count(event, build: build) }
    }

    /// The app or a toy was used, and maybe not for the first time. That's told between ten minutes and ten hours later,
    /// whenever the app is next open, and without which version it is.
    func used(_ toy: Toy) {
        guard isOn else { return }
        let saved = defaults.data(forKey: Self.comingBackKey)
        var comingBack = saved.flatMap { try? JSONDecoder().decode(ComingBack.self, from: $0) } ?? ComingBack()
        comingBack.used(toy, at: .now, wait: .random(in: 600...36_000))
        let due = comingBack.due(at: .now)
        defaults.set(try? JSONEncoder().encode(comingBack), forKey: Self.comingBackKey)
        for event in due { Task { try? await api.count(event, build: "0") } }
    }
}
