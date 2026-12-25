import OuroHX
import PoopalzCore
import SwiftUI

/// Asks for notifications with the reason first, then iOS asks its own question.
struct PushAskView: View {
    let model: AppModel
    let ask: PushAsk
    let done: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            PalArt(pose: .cheer, height: 150, alive: true)
            Text(ask.question).stepTitle().accessibilityIdentifier("push.question")
            PushAskButtons(model: model, done: done)
        }
    }
}

/// What we'd send, then yes or not now.
struct PushAskButtons: View {
    let model: AppModel
    let done: () -> Void
    @State private var working = false

    var body: some View {
        VStack(spacing: 20) {
            Text("We'll only ping you when a pal drops one, reacts or joins you. Never ads, never your health details.").stepWords()
            VStack(spacing: 10) {
                OuroButton("Yes, ping me", systemImage: "bell.fill", size: .lg, shape: .pill, fullWidth: true, loading: working) {
                    working = true
                    Task {
                        await model.enableNotifications()
                        working = false
                        done()
                    }
                }
                .accessibilityIdentifier("onboarding.notify")
                OuroButton("Not now", variant: .plain, fullWidth: true) {
                    model.skipNotifications()
                    done()
                }
                .accessibilityIdentifier("onboarding.skipNotify")
            }
        }
    }
}

/// Tells people from an older version what others can now see, before any of it happens.
struct NewsView: View {
    let done: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            PalArt(pose: .cheer, height: 150, alive: true)
            Text("You might meet a pal's pal").stepTitle().accessibilityIdentifier("news.title")
            Text("Pals who go at the same time can end up in the same loo. So somebody you don't know might be in there too. They won't see your name.\n\nWe also count what gets used, and never store who. [What pals see and what we keep](\(Links.privacy.absoluteString))")
                .stepWords()
                .tint(Palette.accent)
            OuroButton("Got it", size: .lg, shape: .pill, fullWidth: true, action: done)
                .accessibilityIdentifier("news.done")
        }
    }
}

/// Puts the question over whatever is on screen, such as the list you're texting invites from.
@MainActor enum PushAskSheet {
    static func present(_ ask: PushAsk, model: AppModel) async {
        await present(if: { model.pushAsk == ask }, gone: { model.pushAsk = nil }) { PushAskView(model: model, ask: ask, done: $0) }
    }

    /// What changed, once, for somebody who had an older version. However they close it, they've been told.
    static func presentNews(model: AppModel) async {
        // At launch there may be no window yet. Told means shown, so without one it waits for the next launch.
        while UIViewController.top == nil { try? await Task.sleep(for: .milliseconds(100)) }
        await present(if: { model.hasNews && UIViewController.top != nil }, gone: { model.gotNews() }) { NewsView(done: $0) }
    }

    private static func present(if wanted: () -> Bool, gone: @escaping () -> Void, @ViewBuilder _ content: (@escaping () -> Void) -> some View) async {
        // Messages, the share sheet or the page that led here may still be closing, and would take this with it.
        try? await Task.sleep(for: .milliseconds(400))
        await UIViewController.settle()
        guard wanted() else { return }
        guard let top = UIViewController.top else { return gone() }
        // A hosting controller starts outside the app's own theme.
        let sheet = UIHostingController(rootView: AnyView(EmptyView()))
        let question = content { [weak sheet] in sheet?.dismiss(animated: true) }
            .padding(24).padding(.top, 12).ouroTheme(.poopalz)
        // As tall as the question, so "Not now" is never cut off; at large text sizes it fills the screen and scrolls.
        let height = UIHostingController(rootView: question).sizeThatFits(in: CGSize(width: top.view.bounds.width, height: .greatestFiniteMagnitude)).height
        sheet.rootView = AnyView(
            ScrollView { question }
                .scrollBounceBehavior(.basedOnSize)
                .background(Palette.cream.ignoresSafeArea())
                .onDisappear(perform: gone)
        )
        sheet.sheetPresentationController?.detents = [.custom { min(height, $0.maximumDetentValue) }]
        sheet.sheetPresentationController?.preferredCornerRadius = 32
        top.present(sheet, animated: true)
    }
}

extension UIViewController {
    /// Whatever is in front.
    static var top: UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    /// Waits for a closing sheet: opening another over it silently does nothing.
    static func settle() async {
        while top?.transitionCoordinator != nil || top?.isBeingDismissed == true { try? await Task.sleep(for: .milliseconds(50)) }
    }
}
