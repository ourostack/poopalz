import SwiftUI
import Testing
import UIKit
@testable import Poopalz

@MainActor struct ClockTests {
    /// iOS looked at the bar while it was still light, and nobody had it look again once the bar was dark (#535).
    @Test(.timeLimit(.minutes(1))) func theClockTurnsWhiteWhenTheBarDarkensLate() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let clock = try #require(scene.statusBarManager)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: NavigationStack { Color.white.poopalzTopBar("Pals") })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await until { clock.statusBarStyle == .lightContent }
        let stack = try #require(Self.stack(in: window.rootViewController))

        stack.navigationBar.overrideUserInterfaceStyle = .light
        try await until { stack.preferredStatusBarStyle != .lightContent }
        stack.setNeedsStatusBarAppearanceUpdate()
        try await until { clock.statusBarStyle != .lightContent }

        stack.navigationBar.overrideUserInterfaceStyle = .dark
        for _ in 0..<150 where clock.statusBarStyle != .lightContent { try await Task.sleep(for: .milliseconds(20)) }
        #expect(stack.preferredStatusBarStyle == .lightContent)
        #expect(clock.statusBarStyle == .lightContent, "the clock is still black on the brown")
    }

    private static func stack(in page: UIViewController?) -> UINavigationController? {
        page as? UINavigationController ?? page?.children.lazy.compactMap { stack(in: $0) }.first
    }

    private func until(_ done: () -> Bool) async throws {
        while !done() { try await Task.sleep(for: .milliseconds(20)) }
    }
}
