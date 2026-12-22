import Foundation
import MetricKit

/// Apple's MetricKit hands the app its crash and hang reports, usually on the launch after one happened. This keeps
/// them in a queue on disk and sends them with the app's own `send`, so a crash reaches the team without anyone filing
/// feedback, and without a third-party SDK. Nothing is kept or sent while `isEnabled` answers false.
///
/// ```swift
/// let reporter = DiagnosticsReporter(queue: DiagnosticsQueue(fileURL: url), environment: "production", send: post)
/// reporter.start()
/// ```
@MainActor
public final class DiagnosticsReporter: NSObject {
    private let queue: DiagnosticsQueue<DiagnosticsReport>
    private let app: DiagnosticsApp
    private let environment: String?
    private let isEnabled: @MainActor () -> Bool
    private let send: @Sendable (DiagnosticsReport) async -> DiagnosticsSendOutcome
    private var isSubscribed = false

    public init(
        queue: DiagnosticsQueue<DiagnosticsReport>,
        app: DiagnosticsApp = .current(),
        environment: String?,
        isEnabled: @escaping @MainActor () -> Bool = { true },
        send: @escaping @Sendable (DiagnosticsReport) async -> DiagnosticsSendOutcome
    ) {
        self.queue = queue
        self.app = app
        self.environment = environment
        self.isEnabled = isEnabled
        self.send = send
    }

    /// At launch. Subscribing is cheap; MetricKit delivers later, off the launch path. Sends what an earlier launch left.
    public func start() {
        if !isSubscribed {
            isSubscribed = true
            MXMetricManager.shared.add(self)
        }
        Task { await flush() }
    }

    public func receive(_ inputs: [DiagnosticsInput]) async {
        guard isEnabled(), !inputs.isEmpty else { return }
        await queue.enqueue(inputs.map {
            DiagnosticsMapper.report(from: $0, diagnosticID: UUID().uuidString.lowercased(), metadata: app, environment: environment)
        })
        await flush()
    }

    /// Sends what waits, or forgets it when the person has turned reporting off.
    public func flush() async {
        guard isEnabled() else { return await queue.clear() }
        await queue.flush(using: send)
    }
}

extension DiagnosticsReporter: MXMetricManagerSubscriber {
    public nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let inputs = payloads.flatMap(Self.inputs(from:))
        Task { @MainActor in await self.receive(inputs) }
    }

    /// Reads plain values off MetricKit's objects here, so nothing of MetricKit's crosses to the main actor. The
    /// Objective-C exception message (`exceptionReason`) is never read.
    private nonisolated static func inputs(from payload: MXDiagnosticPayload) -> [DiagnosticsInput] {
        func input(_ kind: DiagnosticsReport.Kind, _ diagnostic: MXDiagnostic, tree: MXCallStackTree,
                   crash: MXCrashDiagnostic? = nil, hangSeconds: Double? = nil) -> DiagnosticsInput {
            DiagnosticsInput(
                kind: kind,
                appVersion: diagnostic.applicationVersion,
                buildNumber: diagnostic.metaData.applicationBuildVersion,
                osVersion: diagnostic.metaData.osVersion,
                deviceModel: diagnostic.metaData.deviceType,
                timestampBegin: payload.timeStampBegin,
                timestampEnd: payload.timeStampEnd,
                exceptionType: crash?.exceptionType?.intValue,
                exceptionCode: crash?.exceptionCode?.stringValue,
                signal: crash?.signal?.intValue,
                terminationReason: crash?.terminationReason,
                hangDurationSeconds: hangSeconds,
                callStackTree: tree.jsonRepresentation()
            )
        }
        return (payload.crashDiagnostics ?? []).map { input(.crash, $0, tree: $0.callStackTree, crash: $0) }
            + (payload.hangDiagnostics ?? []).map {
                input(.hang, $0, tree: $0.callStackTree, hangSeconds: $0.hangDuration.converted(to: .seconds).value)
            }
    }
}
