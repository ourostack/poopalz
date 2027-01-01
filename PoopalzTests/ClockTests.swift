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

        try await Task.sleep(for: .seconds(1))

        // Light and dark again with nothing else running in between: given a moment, SwiftUI turns the bar dark itself.
        let bar = stack.navigationBar
        bar.overrideUserInterfaceStyle = .light
        bar.updateTraitsIfNeeded()
        try #require(bar.traitCollection.userInterfaceStyle == .light)
        let before = stack.looks

        bar.overrideUserInterfaceStyle = .dark
        bar.updateTraitsIfNeeded()
        #expect(stack.looks > before, "the bar turned dark and nobody had iOS look at the clock again")
    }

    /// The bar was dark before the page came on, so only the page coming on can have iOS look again.
    @Test(.timeLimit(.minutes(1))) func iOSLooksAtTheClockAgainWhenAPageComesOn() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let stack = CountingStack(rootViewController: UIHostingController(rootView: Color.white.poopalzTopBar("Pals")))
        window.rootViewController = stack
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))

        let page = try #require(stack.topViewController?.first(ClockFollowsBar.Page.self))
        let before = stack.looks
        // Called here, with nothing else running in between, so a look SwiftUI asks for itself can't count.
        page.viewDidAppear(false)
        #expect(stack.looks > before, "the page came on and nobody had iOS look at the clock again")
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

private extension UIViewController {
    func first<Page: UIViewController>(_ type: Page.Type) -> Page? {
        self as? Page ?? children.lazy.compactMap { $0.first(type) }.first
    }
}
