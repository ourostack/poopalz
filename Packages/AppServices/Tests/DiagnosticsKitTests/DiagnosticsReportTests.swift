import Foundation
import Testing
@testable import DiagnosticsKit

/// Moved from Spoonjoy with the code they test.
@Suite("Crash and hang reports")
struct DiagnosticsReportTests {
    private static let metadata = DiagnosticsApp(platform: "ios", appVersion: "1.3", buildNumber: "77", installID: "install-abc")
    private static let begin = Date(timeIntervalSince1970: 1_800_000_000)
    private static let end = Date(timeIntervalSince1970: 1_800_086_400)

    // MARK: Mapping

    @Test("a crash maps to the diagnostics body with the blamed thread's frames")
    func crashMapping() throws {
        let tree = Self.callStackTree(threads: [
            (attributed: false, frames: [Self.frame("Other", offset: 1)]),
            (attributed: true, frames: [Self.frame("Spoonjoy", uuid: "UUID-1", offset: 4096), Self.frame("libswiftCore.dylib", offset: 8192)])
        ])
        let report = DiagnosticsMapper.report(
            from: DiagnosticsInput(
                kind: .crash,
                appVersion: "1.2.2",
                buildNumber: "512",
                osVersion: "iPhone OS 27.1 (25B5)",
                deviceModel: "iPhone18,1",
                timestampBegin: Self.begin,
                timestampEnd: Self.end,
                exceptionType: 1,
                exceptionCode: "18446744073709551615",
                signal: 11,
                terminationReason: "Namespace SIGNAL, Code 11",
                callStackTree: tree
            ),
            diagnosticID: "diag-1",
            metadata: Self.metadata,
            environment: "production"
        )

        #expect(report == DiagnosticsReport(
            kind: .crash,
            diagnosticID: "diag-1",
            installID: "install-abc",
            environment: "production",
            platform: "ios",
            appVersion: "1.2.2",
            buildNumber: "512",
            osVersion: "iPhone OS 27.1 (25B5)",
            deviceModel: "iPhone18,1",
            timestampBegin: "2027-01-15T08:00:00Z",
            timestampEnd: "2027-01-16T08:00:00Z",
            exceptionType: 1,
            signal: 11,
            exceptionCode: "18446744073709551615",
            terminationReason: "Namespace SIGNAL, Code 11",
            frames: [
                .init(binaryName: "Spoonjoy", binaryUUID: "UUID-1", offsetIntoBinaryTextSegment: 4096),
                .init(binaryName: "libswiftCore.dylib", offsetIntoBinaryTextSegment: 8192)
            ]
        ))
    }

    @Test("a hang maps its duration to milliseconds and takes the first thread when none is blamed")
    func hangMapping() {
        let tree = Self.callStackTree(threads: [
            (attributed: false, frames: [Self.frame("Spoonjoy", offset: 12)]),
            (attributed: false, frames: [Self.frame("Other", offset: 99)])
        ])
        let report = DiagnosticsMapper.report(
            from: DiagnosticsInput(kind: .hang, hangDurationSeconds: 2.5, callStackTree: tree),
            diagnosticID: "diag-hang",
            metadata: Self.metadata,
            environment: nil
        )

        #expect(report.kind == .hang)
        #expect(report.hangDurationMilliseconds == 2_500)
        #expect(report.exceptionType == nil)
        #expect(report.signal == nil)
        #expect(report.environment == nil)
        // No version on the diagnostic: the bundle's.
        #expect(report.appVersion == "1.3")
        #expect(report.buildNumber == "77")
        #expect(report.frames == [.init(binaryName: "Spoonjoy", offsetIntoBinaryTextSegment: 12)])
    }

    @Test("hang durations stay between zero and a day, and a non-number is left out")
    func hangDurationRange() {
        func milliseconds(_ seconds: Double) -> Int? {
            DiagnosticsMapper.report(
                from: DiagnosticsInput(kind: .hang, hangDurationSeconds: seconds),
                diagnosticID: "d",
                metadata: DiagnosticsApp(),
                environment: nil
            ).hangDurationMilliseconds
        }
        #expect(milliseconds(-3) == 0)
        #expect(milliseconds(1_000_000) == 86_400_000)
        #expect(milliseconds(.nan) == nil)
        #expect(milliseconds(.infinity) == nil)
    }

    @Test("frames stop at 24, deep chains included, and odd frames are made safe")
    func frameTruncation() throws {
        let deep = (0..<30).map { Self.frame("Bin\($0)", offset: $0) }
        let frames = try #require(DiagnosticsMapper.frames(fromCallStackTree: Self.callStackTree(threads: [(attributed: true, frames: deep)])))
        #expect(frames.count == 24)
        #expect(frames.first?.binaryName == "Bin0")
        #expect(frames.last?.binaryName == "Bin23")

        let odd: [String: Any] = [
            "binaryName": String(repeating: "b", count: 200),
            "binaryUUID": String(repeating: "u", count: 60),
            "offsetIntoBinaryTextSegment": -5,
            "address": 123_456
        ]
        let safe = try #require(DiagnosticsMapper.frames(fromCallStackTree: Self.callStackTree(threads: [(attributed: true, frames: [odd, [:]])])))
        #expect(safe[0].binaryName.count == 120)
        #expect(safe[0].binaryUUID?.count == 40)
        #expect(safe[0].offsetIntoBinaryTextSegment == 0)
        #expect(safe[1] == .init(binaryName: "unknown", offsetIntoBinaryTextSegment: 0))
    }

    @Test("a missing or unreadable call stack tree gives no frames")
    func missingFrames() throws {
        #expect(DiagnosticsMapper.frames(fromCallStackTree: nil) == nil)
        #expect(DiagnosticsMapper.frames(fromCallStackTree: Data("not json".utf8)) == nil)
        #expect(DiagnosticsMapper.frames(fromCallStackTree: Data("[]".utf8)) == nil)
        #expect(DiagnosticsMapper.frames(fromCallStackTree: Data(#"{"callStacks":[]}"#.utf8)) == nil)
        #expect(DiagnosticsMapper.frames(fromCallStackTree: Data(#"{"callStacks":[{"callStackRootFrames":[]}]}"#.utf8)) == nil)
    }

    @Test("strings are trimmed, blanks dropped and long ones cut to the server's limits")
    func stringTruncation() {
        let report = DiagnosticsMapper.report(
            from: DiagnosticsInput(
                kind: .crash,
                appVersion: "   ",
                buildNumber: "",
                osVersion: String(repeating: "o", count: 100),
                deviceModel: "  iPad16,3  ",
                exceptionType: 2_000_000,
                exceptionCode: String(repeating: "9", count: 60),
                signal: -1,
                terminationReason: String(repeating: "r", count: 299) + "🍝🍝"
            ),
            diagnosticID: "  ",
            metadata: DiagnosticsApp(platform: "visionos", appVersion: "  ", buildNumber: nil, installID: String(repeating: "i", count: 70)),
            environment: "local"
        )

        #expect(report.diagnosticID.count == 36)
        // Longer than the server's 64: left out rather than cut, since a cut ID would name another install.
        #expect(report.installID == nil)
        #expect(report.platform == nil)
        #expect(report.appVersion == nil)
        #expect(report.buildNumber == nil)
        #expect(report.osVersion?.count == 80)
        #expect(report.deviceModel == "iPad16,3")
        #expect(report.exceptionType == nil)
        #expect(report.signal == nil)
        #expect(report.exceptionCode?.count == 40)
        // 299 units fit; a pasta is two UTF-16 units, so it does not, and is never split in half.
        #expect(report.terminationReason == String(repeating: "r", count: 299))
        #expect(report.environment == "local")
        #expect(report.frames == nil)
    }

    @Test("the JSON keys are the ones the servers read, and absent fields are left out")
    func wireShape() throws {
        func keys(_ report: DiagnosticsReport) throws -> Set<String> {
            Set(try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as? [String: Any]).keys)
        }
        #expect(try keys(DiagnosticsReport(kind: .hang, diagnosticID: "d")) == ["kind", "diagnosticId"])
        #expect(try keys(DiagnosticsReport(kind: .crash, diagnosticID: "d", installID: "i", frames: [])) == ["kind", "diagnosticId", "installId", "frames"])
    }

    private static func frame(_ name: String, uuid: String? = nil, offset: Int) -> [String: Any] {
        var frame: [String: Any] = ["binaryName": name, "offsetIntoBinaryTextSegment": offset]
        frame["binaryUUID"] = uuid
        return frame
    }

    /// MetricKit's shape: each frame holds the next in `subFrames`.
    private static func callStackTree(threads: [(attributed: Bool, frames: [[String: Any]])]) -> Data {
        let stacks: [[String: Any]] = threads.map { thread in
            var nested: [String: Any]?
            for var frame in thread.frames.reversed() {
                if let nested { frame["subFrames"] = [nested] }
                nested = frame
            }
            return ["threadAttributed": thread.attributed, "callStackRootFrames": nested.map { [$0] } ?? []]
        }
        return try! JSONSerialization.data(withJSONObject: ["callStackPerThread": true, "callStacks": stacks])
    }
}
