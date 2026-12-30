import OuroFeel
import XCTest

/// Asks the recorder what it left out, many launches over. Never merged.
@MainActor
final class LateProbe: XCTestCase {
    func testManyLaunches() {
        continueAfterFailure = true
        for n in 1...20 {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed"]
            app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
            app.launch()
            let react = app.buttons["feed.react"].firstMatch
            guard react.waitForExistence(timeout: 120) else { print("PROBE \(n) no feed"); continue }
            let result = OuroFeel(app).keepsMoving("react.Raised hands", whenPressing: "Close reactions") { react.tap() }
            print("PROBE \(n) passed \(result.passed) takes \(result.measures["takes"] ?? 0) \(result.detections) \(String(describing: result).prefix(300))".replacingOccurrences(of: "\n", with: " "))
            let dir = OuroFeel.recordDirectory
            for file in ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() where file.hasPrefix("probe-") {
                let url = dir.appendingPathComponent(file)
                let words = XCTAttachment(string: (try? String(contentsOf: url, encoding: .utf8)) ?? ""); words.name = String(format: "%02d-%@-%@", n, result.passed ? "passed" : "FAILED", String(file.suffix(12)))
                words.lifetime = .keepAlways; add(words); try? FileManager.default.removeItem(at: url)
            }
            app.terminate()
        }
    }
}
