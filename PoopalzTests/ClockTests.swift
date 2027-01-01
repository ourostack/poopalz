import SwiftUI
import Testing
import UIKit
@testable import Poopalz

@MainActor struct ClockTests {
    /// iOS looked at the bar while it was still light, and nobody had it look again once the bar was dark (#535).
    @Test(.timeLimit(.minutes(1))) func iOSLooksAtTheClockAgainWhenTheBarDarkensLate() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let stack = CountingStack(rootViewController: UIHostingController(rootView: Color.white.poopalzTopBar("Pals")))
        window.rootViewController = stack
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        stack.navigationBar.overrideUserInterfaceStyle = .light
        try await Task.sleep(for: .seconds(1))
        #expect(stack.navigationBar.traitCollection.userInterfaceStyle == .light)
        let before = stack.looks

        stack.navigationBar.overrideUserInterfaceStyle = .dark
        for _ in 0..<150 where stack.looks == before { try await Task.sleep(for: .milliseconds(20)) }
        #expect(stack.looks > before, "the bar turned dark and nobody had iOS look at the clock again")
    }
}

/// Counts how often iOS is asked to look at the clock's colour again.
private final class CountingStack: UINavigationController {
    private(set) var looks = 0

    override func setNeedsStatusBarAppearanceUpdate() {
        looks += 1
        super.setNeedsStatusBarAppearanceUpdate()
    }
}
