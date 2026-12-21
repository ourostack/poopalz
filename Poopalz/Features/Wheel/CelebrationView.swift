import OuroHX
import PoopalzCore
import SwiftUI

/// The send confirmation: the pal pops in sending your note, then cheers as it lands, emoji rain, and you can add
/// private details.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let onDetails: () -> Void
    let onDone: () -> Void

    @State private var shown = false
    @State private var clap = false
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
                ZStack {
                    // The note lands: a teal ring bursts as the pal switches from sending to cheering.
                    if !reduceMotion {
                        Circle()
                            .strokeBorder(Palette.teal, lineWidth: clap ? 1 : 10)
                            .frame(width: 60, height: 60)
                            .scaleEffect(clap ? 3.4 : 0.2)
                            .opacity(clap ? 0 : 0.9)
                            .offset(y: -40)
                    }
                    PalArt(pose: clap ? .cheer : .send, height: 190, alive: shown)
                        .id(clap)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                        .scaleEffect(shown ? (clap ? 1 : 1.12) : 0.35)
                        .rotationEffect(.degrees(shown ? 0 : -10))
                }
                .frame(height: 210)
                Text(celebration.sent ? "Dropped! \(celebration.type.emoji)" : "Logged! \(celebration.type.emoji)")
                    .font(.poopalz(.largeTitle, weight: .heavy))
                    .foregroundStyle(Palette.accent)
                    .accessibilityIdentifier("celebration.title")
                Text(celebration.message)
                    .font(.poopalz(.body, weight: .medium))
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
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
            }
            .padding(28)
            .opacity(shown ? 1 : 0)
        }
        .sensoryFeedback(.success, trigger: shown)
        .sensoryFeedback(.impact(weight: .heavy), trigger: clap)
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.5)) { shown = true }
            // Hands meet a beat after they arrive: the clap.
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6).delay(0.7)) { clap = true }
            AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
        }
        .accessibilityAddTraits(.isModal)
    }
}
