import OuroHX
import PoopalzCore
import SwiftUI

/// First run: the pals say hi, you pick a name, and (if you like) notifications.
struct OnboardingView: View {
    enum Step { case hello, name, notifications }

    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .hello
    @State private var name = ""
    @State private var nameError: String?
    @State private var working = false
    @State private var arrived = false
    @State private var highFive = 0
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            switch step {
            case .hello: hello.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            case .name: nameStep.transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            case .notifications: notifications.transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.82), value: step)
        .background(Palette.cream.ignoresSafeArea())
    }

    // MARK: Hello

    private var hello: some View {
        VStack(spacing: 20) {
            PalArt(pose: .highFive, height: 220)
                .scaleEffect(arrived ? 1 : 0.6)
                .rotationEffect(.degrees(arrived ? 0 : -8))
                .opacity(arrived ? 1 : 0)
                .onTapGesture { highFive += 1 }
                .scaleEffect(highFive % 2 == 0 ? 1 : 1.06)
                .animation(.spring(response: 0.25, dampingFraction: 0.4), value: highFive)
                .sensoryFeedback(.impact(weight: .medium), trigger: highFive)
            VStack(spacing: 8) {
                Text("Poopalz")
                    .font(.poopalz(.largeTitle, weight: .heavy))
                    .foregroundStyle(Palette.accent)
                    .accessibilityAddTraits(.isHeader)
                Text("Because sharing is caring.")
                    .font(.poopalz(.title3, weight: .semibold))
                    .foregroundStyle(Palette.cocoa)
            }
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived ? 0 : 12)
            Text("Tell your pals when you go, high-five each other, and keep a private log of your gut that only you can see.")
                .font(.body)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .opacity(arrived ? 1 : 0)
            OuroButton("Say hi to the pals", size: .lg, shape: .pill, fullWidth: true, haptic: .started) {
                step = .name
            }
            .padding(.top, 8)
            .opacity(arrived ? 1 : 0)
            .accessibilityIdentifier("onboarding.start")
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.6).delay(0.1)) { arrived = true }
        }
    }

    // MARK: Name

    private var nameStep: some View {
        VStack(spacing: 20) {
            PalArt(pose: .wave, height: 150)
            Text("What should your pals call you?")
                .font(.poopalz(.title2))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            OuroTextField("Display name", text: $name, placeholder: "Ari", description: "Your pals see this. You can change it later.",
                          error: nameError, required: true, onSubmit: submitName)
                .focused($nameFocused)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("onboarding.name")
            OuroButton("Continue", size: .lg, shape: .pill, fullWidth: true, loading: working, haptic: .finished) {
                submitName()
            }
            .accessibilityIdentifier("onboarding.continue")
        }
        .onAppear { nameFocused = true }
    }

    private func submitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            nameError = "Pick a name, even a silly one."
            return
        }
        guard trimmed.count <= 40 else {
            nameError = "Keep it under 40 characters."
            return
        }
        nameError = nil
        nameFocused = false
        // The account is made on the last step, so onboarding finishes before the tabs appear.
        pendingName = trimmed
        step = .notifications
    }

    @State private var pendingName = ""

    // MARK: Notifications

    private var notifications: some View {
        VStack(spacing: 20) {
            PalArt(pose: .cheer, height: 170)
            Text("Want a heads-up when your pals go?")
                .font(.poopalz(.title2))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("We'll only ping you for your pals' drops and reactions. Never ads, never your health details.")
                .font(.body)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            VStack(spacing: 10) {
                OuroButton("Yes, ping me", systemImage: "bell.fill", size: .lg, shape: .pill, fullWidth: true, loading: working) {
                    finish(notifications: true)
                }
                .accessibilityIdentifier("onboarding.notify")
                OuroButton("Not now", variant: .plain, fullWidth: true) {
                    finish(notifications: false)
                }
                .accessibilityIdentifier("onboarding.skipNotify")
            }
        }
    }

    private func finish(notifications: Bool) {
        working = true
        Task {
            if notifications { _ = await model.enableNotifications() } else { model.skipNotifications() }
            let online = await model.createAccount(name: pendingName)
            working = false
            if !online {
                toast("You're in! We'll finish setting up when you're online.", tone: .secondary, systemImage: "wifi.slash")
            }
        }
    }
}
