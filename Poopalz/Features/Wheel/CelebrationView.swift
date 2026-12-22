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
            // A whole phone screen has room for the pal above the words. Half of an open Duo held tall does not, so there
            // the pal stands beside them; at the largest text sizes that scrolls.
            ViewThatFits(in: .vertical) {
                VStack(spacing: 18) {
                    pal(height: 190)
                        .frame(height: 210)
                    title(.largeTitle)
                    message
                    VStack(spacing: 10) {
                        detailsButton(size: .lg)
                        doneButton
                    }
                    .padding(.top, 6)
                    promise
                }
                .padding(28)
                compact
                ScrollView { compact }
            }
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

    /// The short page: the pal beside the words, the two buttons side by side.
    private var compact: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                pal(height: 96)
                    .frame(width: 96, height: 104)
                VStack(alignment: .leading, spacing: 4) {
                    title(.title2)
                    message
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                doneButton
                detailsButton(size: .md)
            }
            promise
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func pal(height: CGFloat) -> some View {
        ZStack {
            // The note lands: a teal ring bursts as the pal switches from sending to cheering.
            if !reduceMotion {
                Circle()
                    .strokeBorder(Palette.teal, lineWidth: clap ? 1 : 10)
                    .frame(width: 60, height: 60)
                    .scaleEffect(clap ? height / 56 : 0.2)
                    .opacity(clap ? 0 : 0.9)
                    .offset(y: -height / 5)
            }
            PalArt(pose: clap ? .cheer : .send, height: height, alive: shown)
                .id(clap)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .scaleEffect(shown ? (clap ? 1 : 1.12) : 0.35)
                .rotationEffect(.degrees(shown ? 0 : -10))
        }
    }

    private func title(_ style: Font.TextStyle) -> some View {
        Text(celebration.sent ? "Dropped! \(celebration.type.emoji)" : "Logged! \(celebration.type.emoji)")
            .font(.poopalz(style, weight: .heavy))
            .foregroundStyle(Palette.accent)
            .accessibilityIdentifier("celebration.title")
    }

    private var message: some View {
        Text(celebration.message)
            .font(.poopalz(.body, weight: .medium))
            .foregroundStyle(Palette.cocoa)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detailsButton(size: OuroButtonSize) -> some View {
        OuroButton("Add private details", systemImage: "lock.fill", size: size, shape: .pill, fullWidth: true, action: onDetails)
            .accessibilityIdentifier("celebration.details")
    }

    private var doneButton: some View {
        OuroButton("Done", variant: .plain, fullWidth: true, action: onDone)
            .accessibilityIdentifier("celebration.done")
    }

    private var promise: some View {
        Text("Details stay on this phone. Never shared.")
            .font(.poopalz(.footnote, weight: .medium))
            .foregroundStyle(Palette.muted)
    }
}
