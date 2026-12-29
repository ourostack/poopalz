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

/// The same question on the page you're on, for as long as there's something new to hear about. Nothing opens by itself:
/// iOS only asks its own once you tap yes.
struct PushAskCard: View {
    @Environment(AppModel.self) private var model
    /// A line and its buttons, where there isn't room for a card.
    var isSmall = false

    var body: some View {
        if let ask = model.pushAsk, isSmall {
            VStack(spacing: 0) {
                Text(ask.question)
                    .font(.poopalz(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.cocoa)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("push.question")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons }
                    VStack(spacing: 4) { buttons }
                }
            }
            .transition(.opacity)
        } else if let ask = model.pushAsk {
            PoopalzCard {
                VStack(spacing: 10) {
                    Text(ask.question)
                        .font(.poopalz(.headline))
                        .foregroundStyle(Palette.cocoa)
                        .accessibilityIdentifier("push.question")
                    Text("Only ever about your pals. Never ads.")
                        .font(.poopalz(.footnote, weight: .regular))
                        .foregroundStyle(Palette.muted)
                    // Side by side unless the words are too big for that.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons }
                        VStack(spacing: 4) { buttons }
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var buttons: some View {
        OuroButton("Yes, ping me", systemImage: "bell.fill", shape: .pill) { Task { await model.enableNotifications() } }
            .accessibilityIdentifier("onboarding.notify")
        OuroButton("Not now", variant: .plain) { withAnimation(.smooth) { model.skipNotifications() } }
            .accessibilityIdentifier("onboarding.skipNotify")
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
