import Foundation

/// A crash or hang that Apple's MetricKit handed the app, as the app sends it to its own server.
/// It says where the code stopped (each frame's binary name, UUID and offset) and nothing more: no symbols, no
/// addresses, no exception message and nothing a person typed.
public struct DiagnosticsReport: Codable, Equatable, Identifiable, Sendable {
    public var id: String { diagnosticID }

    public enum Kind: String, Codable, Equatable, Sendable {
        case crash
        case hang
    }

    public struct Frame: Codable, Equatable, Sendable {
        public let binaryName: String
        public let binaryUUID: String?
        public let offsetIntoBinaryTextSegment: Int

        public init(binaryName: String, binaryUUID: String? = nil, offsetIntoBinaryTextSegment: Int) {
            self.binaryName = binaryName
            self.binaryUUID = binaryUUID
            self.offsetIntoBinaryTextSegment = offsetIntoBinaryTextSegment
        }
    }

    public let kind: Kind
    /// Made when the report is queued and kept across retries, so the server can drop a report it already has.
    public let diagnosticID: String
    public let installID: String?
    public let environment: String?
    public let platform: String?
    public let appVersion: String?
    public let buildNumber: String?
    public let osVersion: String?
    public let deviceModel: String?
    public let timestampBegin: String?
    public let timestampEnd: String?
    public let exceptionType: Int?
    public let signal: Int?
    public let exceptionCode: String?
    public let terminationReason: String?
    public let hangDurationMilliseconds: Int?
    public let frames: [Frame]?

    private enum CodingKeys: String, CodingKey {
        case kind
        case diagnosticID = "diagnosticId"
        case installID = "installId"
        case environment
        case platform
        case appVersion
        case buildNumber
        case osVersion
        case deviceModel
        case timestampBegin
        case timestampEnd
        case exceptionType
        case signal
        case exceptionCode
        case terminationReason
        case hangDurationMilliseconds
        case frames
    }

    public init(
        kind: Kind,
        diagnosticID: String,
        installID: String? = nil,
        environment: String? = nil,
        platform: String? = nil,
        appVersion: String? = nil,
        buildNumber: String? = nil,
        osVersion: String? = nil,
        deviceModel: String? = nil,
        timestampBegin: String? = nil,
        timestampEnd: String? = nil,
        exceptionType: Int? = nil,
        signal: Int? = nil,
        exceptionCode: String? = nil,
        terminationReason: String? = nil,
        hangDurationMilliseconds: Int? = nil,
        frames: [Frame]? = nil
    ) {
        self.kind = kind
        self.diagnosticID = diagnosticID
        self.installID = installID
        self.environment = environment
        self.platform = platform
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.timestampBegin = timestampBegin
        self.timestampEnd = timestampEnd
        self.exceptionType = exceptionType
        self.signal = signal
        self.exceptionCode = exceptionCode
        self.terminationReason = terminationReason
        self.hangDurationMilliseconds = hangDurationMilliseconds
        self.frames = frames
    }
}

/// What the app read off one MetricKit diagnostic, as plain values, so the mapping can be tested without MetricKit.
/// `callStackTree` is `MXCallStackTree.jsonRepresentation()`.
public struct DiagnosticsInput: Equatable, Sendable {
    public let kind: DiagnosticsReport.Kind
    public let appVersion: String?
    public let buildNumber: String?
    public let osVersion: String?
    public let deviceModel: String?
    public let timestampBegin: Date?
    public let timestampEnd: Date?
    public let exceptionType: Int?
    /// `MXCrashDiagnostic.exceptionCode` as text: the number can be larger than JSON numbers hold exactly.
    public let exceptionCode: String?
    public let signal: Int?
    public let terminationReason: String?
    public let hangDurationSeconds: Double?
    public let callStackTree: Data?

    public init(
        kind: DiagnosticsReport.Kind,
        appVersion: String? = nil,
        buildNumber: String? = nil,
        osVersion: String? = nil,
        deviceModel: String? = nil,
        timestampBegin: Date? = nil,
        timestampEnd: Date? = nil,
        exceptionType: Int? = nil,
        exceptionCode: String? = nil,
        signal: Int? = nil,
        terminationReason: String? = nil,
        hangDurationSeconds: Double? = nil,
        callStackTree: Data? = nil
    ) {
        self.kind = kind
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.timestampBegin = timestampBegin
        self.timestampEnd = timestampEnd
        self.exceptionType = exceptionType
        self.exceptionCode = exceptionCode
        self.signal = signal
        self.terminationReason = terminationReason
        self.hangDurationSeconds = hangDurationSeconds
        self.callStackTree = callStackTree
    }
}

/// Turns what MetricKit reported into a report the server accepts: every string cut to the server's limit, every
/// number kept in its range, and at most 24 frames from one thread.
public enum DiagnosticsMapper {
    public static let maximumFrames = 24

    public static func report(
        from input: DiagnosticsInput,
        diagnosticID: String,
        metadata: DiagnosticsApp,
        environment: String?
    ) -> DiagnosticsReport {
        DiagnosticsReport(
            kind: input.kind,
            diagnosticID: clipped(diagnosticID, to: 80) ?? UUID().uuidString,
            installID: metadata.installID.flatMap { DiagnosticsApp.isValidInstallID($0) ? $0 : nil },
            environment: clipped(environment, to: 40),
            platform: ["ios", "macos"].contains(metadata.platform ?? "") ? metadata.platform : nil,
            appVersion: clipped(input.appVersion, to: 40) ?? clipped(metadata.appVersion, to: 40),
            buildNumber: clipped(input.buildNumber, to: 40) ?? clipped(metadata.buildNumber, to: 40),
            osVersion: clipped(input.osVersion, to: 80),
            deviceModel: clipped(input.deviceModel, to: 80),
            timestampBegin: input.timestampBegin.map { $0.formatted(.iso8601) },
            timestampEnd: input.timestampEnd.map { $0.formatted(.iso8601) },
            exceptionType: input.exceptionType.flatMap { within($0, 0...1_000_000) },
            signal: input.signal.flatMap { within($0, 0...1_000) },
            exceptionCode: clipped(input.exceptionCode, to: 40),
            terminationReason: clipped(input.terminationReason, to: 300),
            hangDurationMilliseconds: input.hangDurationSeconds.flatMap(milliseconds),
            frames: frames(fromCallStackTree: input.callStackTree)
        )
    }

    /// The thread MetricKit blames (`threadAttributed`), else the first one: its root frame, then each first
    /// sub-frame, top 24.
    static func frames(fromCallStackTree data: Data?) -> [DiagnosticsReport.Frame]? {
        guard let data,
              let tree = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let stacks = tree["callStacks"] as? [[String: Any]],
              let stack = stacks.first(where: { $0["threadAttributed"] as? Bool == true }) ?? stacks.first,
              var frame = (stack["callStackRootFrames"] as? [[String: Any]])?.first else {
            return nil
        }

        var frames: [DiagnosticsReport.Frame] = []
        while frames.count < maximumFrames {
            frames.append(DiagnosticsReport.Frame(
                binaryName: clipped(frame["binaryName"] as? String, to: 120) ?? "unknown",
                binaryUUID: clipped(frame["binaryUUID"] as? String, to: 40),
                offsetIntoBinaryTextSegment: max(0, (frame["offsetIntoBinaryTextSegment"] as? NSNumber)?.intValue ?? 0)
            ))
            guard let next = (frame["subFrames"] as? [[String: Any]])?.first else {
                break
            }
            frame = next
        }
        return frames
    }

    /// Trimmed, nil when blank, and cut to `limit` UTF-16 units (how the server counts) on a character boundary.
    public static func clipped(_ value: String?, to limit: Int) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        var result = ""
        var units = 0
        for character in trimmed {
            let width = character.utf16.count
            if units + width > limit {
                break
            }
            result.append(character)
            units += width
        }
        return result
    }

    private static func within(_ value: Int, _ range: ClosedRange<Int>) -> Int? {
        range.contains(value) ? value : nil
    }

    private static func milliseconds(_ seconds: Double) -> Int? {
        guard seconds.isFinite else {
            return nil
        }
        return Int(min(max((seconds * 1_000).rounded(), 0), 86_400_000))
    }
}
