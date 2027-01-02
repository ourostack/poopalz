import XCTest

extension XCUIApplication {
    /// The app with nothing saved the first time a test opens it, and with what the test did when it opens again.
    static func fresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FRESH"] = UUID().uuidString
        return app
    }
}
