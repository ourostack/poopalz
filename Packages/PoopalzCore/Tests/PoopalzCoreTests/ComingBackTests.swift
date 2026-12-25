import Foundation
import PoopalzCore
import Testing

struct ComingBackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func day(_ days: Double) -> Date { start + days * 86_400 }

    @Test func saysOnceInWeeksOneTwoFourAndEight() {
        var phone = ComingBack()
        var told: [Double: [String]] = [:]
        for days in stride(from: 0.0, to: 70, by: 1) {
            for _ in 0..<3 { phone.used(.loo, at: day(days), wait: 0) }
            let due = phone.due(at: day(days)).map(\.rawValue)
            if !due.isEmpty { told[days] = due }
        }
        #expect(told == [0: ["first_loo"], 7: ["again_w1_loo"], 14: ["again_w2_loo"], 28: ["again_w4_loo"], 56: ["again_w8_loo"]])
    }

    @Test func aPhoneThatIsUsedDailyCountsOnceAWeek() {
        var phone = ComingBack()
        var weeks = 0
        for days in 0..<28 {
            phone.used(.app, at: day(Double(days)), wait: 0)
            weeks += phone.due(at: day(Double(days))).count { $0.rawValue == "used_this_week" }
        }
        #expect(weeks == 4)
    }

    @Test func waitsBeforeSayingSoAndKeepsWaitingWhileTheAppIsShut() throws {
        var phone = ComingBack()
        phone.used(.loo, at: start, wait: 3600)
        #expect(phone.due(at: start + 3599).isEmpty)
        phone = try JSONDecoder().decode(ComingBack.self, from: JSONEncoder().encode(phone))
        #expect(phone.due(at: day(3)).map(\.rawValue) == ["first_loo"])
        #expect(phone.due(at: day(3)).isEmpty)
    }
}
