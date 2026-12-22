import Foundation
import Synchronization
import Testing
@testable import DiagnosticsKit

@Suite("The queue on disk")
struct DiagnosticsQueueTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "ouro-diagnostics-\(UUID().uuidString)/queue.json")

    private func report(_ id: String, _ kind: DiagnosticsReport.Kind = .crash) -> DiagnosticsReport { DiagnosticsReport(kind: kind, diagnosticID: id) }
    private func queue(capacity: Int = 50) -> DiagnosticsQueue<DiagnosticsReport> { DiagnosticsQueue(fileURL: file, capacity: capacity) }

    @Test("it survives a relaunch, keeps one copy of each and holds the newest 50")
    func persistence() async {
        let first = queue()
        await first.enqueue((0..<45).map { report("d\($0)") })
        await first.enqueue((40..<55).map { report("d\($0)", .hang) })
        let pending = await queue().pending()
        #expect(pending.map(\.id) == (5..<55).map { "d\($0)" })
        #expect(pending.first { $0.id == "d42" }?.kind == .crash)
    }

    @Test("a flush drops what was sent or refused and stops at the first that must wait")
    func flushRules() async {
        let first = queue()
        await first.enqueue(["ok", "bad", "later", "after"].map { report($0) })
        let result = await first.flush { ["ok": .accepted, "bad": .rejected][$0.id] ?? .retryLater }
        #expect(result == DiagnosticsFlushResult(sent: 1, dropped: 1, remaining: 2))
        #expect(await queue().pending().map(\.id) == ["later", "after"])
        #expect(await first.flush { _ in .accepted } == DiagnosticsFlushResult(sent: 2, dropped: 0, remaining: 0))
        #expect(await queue().pending().isEmpty)
    }

    @Test("clearing during a send stops the rest from going out")
    func clearMidFlush() async {
        let first = queue()
        await first.enqueue([report("a"), report("b")])
        let sent = Mutex<[String]>([])
        await first.flush { item in
            sent.withLock { $0.append(item.id) }
            await first.clear()
            return .accepted
        }
        #expect(sent.withLock { $0 } == ["a"])
    }

    @Test("an unreadable file starts empty")
    func garbage() async throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: file)
        #expect(await queue().pending().isEmpty)
    }

    @Test("2xx is taken, 4xx is refused for good, and a busy or broken server is tried again", arguments: [
        (202, DiagnosticsSendOutcome.accepted), (400, .rejected), (401, .rejected), (413, .rejected),
        (408, .retryLater), (429, .retryLater), (500, .retryLater), (503, .retryLater),
    ])
    func outcomes(status: Int, outcome: DiagnosticsSendOutcome) { #expect(DiagnosticsSendOutcome(status: status) == outcome) }

    @Test("with reporting off nothing is kept, and what waited is forgotten")
    @MainActor func optOut() async {
        var on = true
        let waiting = queue()
        let sent = Mutex(0)
        let reporter = DiagnosticsReporter(queue: waiting, app: DiagnosticsApp(), environment: nil, isEnabled: { on }) { _ in
            sent.withLock { $0 += 1 }
            return .retryLater
        }
        await reporter.receive([DiagnosticsInput(kind: .crash)])
        #expect(await waiting.pending().count == 1)
        on = false
        await reporter.receive([DiagnosticsInput(kind: .hang)])
        await reporter.flush()
        #expect(await waiting.pending().isEmpty)
        #expect(sent.withLock { $0 } == 1)
    }
}
