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

/// Puts the question over whatever is on screen, such as the list you're texting invites from.
@MainActor enum PushAskSheet {
    static func present(_ ask: PushAsk, model: AppModel) async {
        // Messages, the share sheet or the page that led here may still be closing, and would take this with it.
        try? await Task.sleep(for: .milliseconds(400))
        await UIViewController.settle()
        guard model.pushAsk == ask else { return }
        guard let top = UIViewController.top else { return model.pushAsk = nil }
        // A hosting controller starts outside the app's own theme.
        let sheet = UIHostingController(rootView: AnyView(EmptyView()))
        let question = PushAskView(model: model, ask: ask) { [weak sheet] in sheet?.dismiss(animated: true) }
            .padding(24).padding(.top, 12).ouroTheme(.poopalz)
        // As tall as the question, so "Not now" is never cut off; at large text sizes it fills the screen and scrolls.
        let height = UIHostingController(rootView: question).sizeThatFits(in: CGSize(width: top.view.bounds.width, height: .greatestFiniteMagnitude)).height
        sheet.rootView = AnyView(
            ScrollView { question }
                .scrollBounceBehavior(.basedOnSize)
                .background(Palette.cream.ignoresSafeArea())
                .onDisappear { model.pushAsk = nil }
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
