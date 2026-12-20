import OuroHX
import PoopalzCore
import SwiftUI

/// The payoff after a drop: the pals cheer, emoji rain, and you can add private details.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let onDetails: () -> Void
    let onDone: () -> Void

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.cream.opacity(0.97).ignoresSafeArea()
                .onTapGesture(perform: onDone)
            if !reduceMotion {
                EmojiConfetti(symbols: [celebration.type.emoji, "💩", "🎉", "🙌", celebration.type.emoji])
                    .ignoresSafeArea()
            }
            VStack(spacing: 18) {
                PalArt(pose: .cheer, height: 200)
                    .scaleEffect(shown ? 1 : 0.4)
                    .rotationEffect(.degrees(shown ? 0 : -14))
                Text(celebration.sent ? "Dropped! \(celebration.type.emoji)" : "Logged! \(celebration.type.emoji)")
                    .font(.poopalz(.largeTitle, weight: .heavy))
                    .foregroundStyle(Palette.accent)
                    .accessibilityIdentifier("celebration.title")
                Text(celebration.message)
                    .font(.body)
                    .foregroundStyle(Palette.cocoa)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    OuroButton("Add private details", systemImage: "lock.fill", size: .lg, shape: .pill, fullWidth: true, action: onDetails)
                        .accessibilityIdentifier("celebration.details")
                    OuroButton("Done", variant: .plain, fullWidth: true, action: onDone)
                        .accessibilityIdentifier("celebration.done")
                }
                .padding(.top, 6)
                Text("Details stay on this phone. Never shared.")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
            }
            .padding(28)
            .opacity(shown ? 1 : 0)
        }
        .sensoryFeedback(.success, trigger: shown)
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.55)) { shown = true }
            AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
        }
        .accessibilityAddTraits(.isModal)
    }
}
