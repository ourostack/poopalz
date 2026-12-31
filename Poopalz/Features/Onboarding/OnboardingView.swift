import OuroHX
import PoopalzCore
import SwiftUI
import UIKit

/// First run: the pals say hi, you sign in, pick a name and handle, and bring a pal. Notifications
/// are asked for when there's something to hear about. Someone coming back only signs in.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    @State private var highFive = 0
    @State private var codeSent = false

    /// On unless you turn it off, right where you pick your name.
    @OuroKeptState private var findable = true
    /// The name step without its mascot. It starts at an iPhone 17's height, so the mascot doesn't flash up if the keyboard is already there.
    @State private var profileHeight: CGFloat = 404
    private static let stepPadding: CGFloat = 16
    /// With less height than this, the name step closes up so its question and its button both show (#390). Above its keyboard an
    /// iPhone SE has 387 points, a 13 mini 418 and an iPhone 17 about 478.
    private static let tightHeight: CGFloat = 430
    private static let titleID = "profile.title", stepID = "step"
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { screen in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if model.inviteIsDead, textSize.isAccessibilitySize { DeadInviteNote().padding(.bottom, 20) }
                        Group {
                            switch model.step {
                            case .hello: hello
                            case .signIn: signIn
                            case .profile: profile(proxy, height: screen.size.height)
                            case .duo: DuoStep()
                            case .notifications: notifications
                            }
                        }
                        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                                          removal: .move(edge: .leading).combined(with: .opacity)))
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, Self.stepPadding)
                    // At least the screen's height, so a short step sits in the middle and a tall one scrolls.
                    .frame(maxWidth: .infinity, minHeight: screen.size.height)
                    .id(Self.stepID)
                }
                .onChange(of: model.deadInvites) { if textSize.isAccessibilitySize { proxy.scrollTo(Self.stepID, anchor: .top) } }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.82), value: model.step)
                // A step too tall for the screen scrolls, but never behind the clock.
                .overlay(alignment: .top) {
                    Palette.cream
                        .frame(height: screen.safeAreaInsets.top)
                        .offset(y: -screen.safeAreaInsets.top)
                        .allowsHitTesting(false)
                }
            }
        }
        // Above the steps, so every one shows it however far it's scrolled. In the largest text it can be taller than the
        // screen, so there it scrolls with the step.
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.inviteIsDead, !textSize.isAccessibilitySize {
                DeadInviteNote()
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
            }
        }
        .background(Palette.cream.ignoresSafeArea())
    }

    // MARK: Hello

    private var hello: some View {
        VStack(spacing: 20) {
            PalArt(pose: .wave, height: 200, alive: arrived)
                .scaleEffect(arrived ? 1 : 0.6)
                .rotationEffect(.degrees(arrived ? 0 : -8))
                .opacity(arrived ? 1 : 0)
                .onTapGesture { highFive += 1 }
                .scaleEffect(highFive % 2 == 0 ? 1 : 1.06)
                .animation(.spring(response: 0.25, dampingFraction: 0.4), value: highFive)
                .sensoryFeedback(.impact(weight: .medium), trigger: highFive)
            VStack(spacing: 10) {
                // His wordmark: the letters and the two pals in the "oo", from his 2016 logo.
                Wordmark()
                    .frame(maxWidth: 300)
                    .accessibilityAddTraits(.isHeader)
                Text("Because sharing is caring.")
                    .font(.poopalz(.title3, weight: .medium))
                    .foregroundStyle(Palette.accent)
            }
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived ? 0 : 12)
            Text(model.inviter.map { "\($0.name) (@\($0.handle)) wants to be your pal. You'll each know when the other one goes." }
                ?? "Take a 💩. Tell a pal. High-five about it. And keep a private log of your gut.")
                .stepWords()
                .opacity(arrived ? 1 : 0)
                .accessibilityIdentifier("onboarding.words")
            OuroButton(model.inviter.map { "Say hi to \($0.name)" } ?? "Say hi to the pals", size: .lg, shape: .pill, fullWidth: true, haptic: .started) {
                model.step = .signIn
            }
            .padding(.top, 8)
            .opacity(arrived ? 1 : 0)
            .accessibilityIdentifier("onboarding.start")
            if model.inviter == nil { PasteInvite().opacity(arrived ? 1 : 0) }
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.6).delay(0.1)) { arrived = true }
        }
    }

    // MARK: Sign in

    private var signIn: some View {
        VStack(spacing: 20) {
            if !codeSent {
                PalArt(pose: .point, height: 130, alive: true)
                VStack(spacing: 8) {
                    Text(model.account == nil ? "Who goes there?" : "Keep your pals for good").stepTitle()
                    Text(model.account == nil
                        ? "Sign in so your handle and pals follow you to your next phone. Been here before? Sign in the same way as last time."
                        : "Sign in once and your handle and pals follow you to your next phone. Nothing here changes.")
                        .stepWords()
                }
            }
            if let error = model.stepError { OuroBanner(error, tone: .destructive) }
            SignInOptions(
                codeSent: $codeSent,
                apple: { try await model.signIn(.apple(identityToken: $0.identityToken, nonce: $0.rawNonce, code: $0.authorizationCode), name: $0.fullName) },
                sendCode: { try await model.sendSignInCode(to: $0.address) },
                useCode: { try await model.signIn(code: $0) }
            )
            // A real Link: an address put into Markdown from a variable never opened.
            Link(destination: Links.privacy) {
                Text("Your gut log is private. \(Text("How we handle your data").foregroundStyle(Palette.accent))")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    // 44 points to hit, in the room the words take.
                    .padding(.vertical, 14)
                    .contentShape(.rect)
            }
            .padding(.vertical, -14)
            .accessibilityIdentifier("signin.privacy")
        }
    }

    // MARK: Name and handle

    /// The mascot shows when everything else leaves it room. With the keyboard up on an iPhone, it doesn't.
    private func profile(_ page: ScrollViewProxy, height: CGFloat) -> some View {
        let pal: CGFloat = 120, gap: CGFloat = 20
        let roomForPal = height >= pal + gap + profileHeight + 2 * Self.stepPadding
        return VStack(spacing: 0) {
            // Shrunk, not removed, so the page glides as the keyboard comes and goes.
            PalArt(pose: .proud, height: roomForPal ? pal : 0, alive: true)
                .padding(.bottom, roomForPal ? gap : 0)
                .opacity(roomForPal ? 1 : 0)
                .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: roomForPal)
            profileFields(page, gap: gap, height: height)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { profileHeight = $0 }
        }
    }

    private func profileFields(_ page: ScrollViewProxy, gap: CGFloat, height: CGFloat) -> some View {
        let tight = height < Self.tightHeight
        return VStack(spacing: tight ? 10 : gap) {
            Group { if tight { oneLineTitle } else { profileTitle.stepTitle() } }
                .id(Self.titleID)
            ProfileForm(name: model.appleName, handle: Handle.suggestion(from: model.appleName), saveLabel: "That's me", findable: $findable, tight: tight,
                        reveal: { reveal($0, on: page, tight: tight) }) { name, handle in
                try await model.createAccount(name: name, handle: handle, findable: findable)
            }
        }
    }

    /// To the button, unless it's `tight`: then to the question until you have a name, and then to the
    /// name's label. Nothing here measures: on an iPhone Duo the page is told it has 16 points more than the keyboard leaves. For
    /// the same reason the handle goes to the very end of the page, so that the padding is what gets covered.
    private func reveal(_ typing: ProfileForm.Typing, on page: ScrollViewProxy, tight: Bool) {
        switch typing {
        case _ where !tight: page.scrollTo(ProfileForm.saveID, anchor: .bottom)
        case .firstName: page.scrollTo(Self.titleID, anchor: .top)
        case .name: page.scrollTo(ProfileForm.nameID, anchor: .top)
        case .handle: page.scrollTo(Self.stepID, anchor: .bottom)
        }
    }

    private let profileTitle = Text("What should your pals call you?")

    /// On one line, a little smaller if that's what it takes. In larger text it wraps, as anywhere else.
    private var oneLineTitle: some View {
        ViewThatFits(in: .horizontal) {
            profileTitle.stepTitle().lineLimit(1)
            profileTitle.stepTitle(.title3).lineLimit(1)
            profileTitle.stepTitle()
        }
    }

    // MARK: Notifications

    private var notifications: some View {
        PushAskView(model: model, ask: .pals) { model.finishOnboarding() }
    }
}

/// For someone whose pal invited them before they had the app: the invite page put the link on the clipboard. Apple's own
/// paste button reads it, so there's no permission prompt, and only when there's something to paste.
private struct PasteInvite: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var something = false
    @State private var unreadable = false
    @State private var looking = false

    /// An invite is waiting and nobody could say who it's from, now or before the app was closed.
    private var kept: Bool { model.pendingInvite != nil && model.inviter == nil && model.inviteUnanswered }

    private var words: String {
        if unreadable { return "Couldn't read an invite in that. Copy your pal's link and paste it here." }
        return kept ? "Couldn't check that invite. We've kept it, so you can try again or carry on." : "Did a pal invite you? Paste their link and see who it is."
    }

    var body: some View {
        VStack(spacing: 8) {
            if something || kept {
                Text(words)
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if kept {
                    OuroButton("Try again", variant: .soft, shape: .pill, loading: looking) { look { await model.checkInvite(); return true } }
                        .accessibilityIdentifier("onboarding.paste.again")
                }
                if something {
                    PasteButton(payloadType: String.self) { pasted in Task { @MainActor in look { await model.claimInvite(pasted.first ?? "") } } }
                        .buttonBorderShape(.capsule)
                        .tint(Palette.accent)
                        .disabled(looking)
                        .accessibilityIdentifier("onboarding.paste")
                }
            }
        }
        .onChange(of: phase, initial: true) { something = UIPasteboard.general.hasStrings || UIPasteboard.general.hasURLs }
    }

    private func look(_ asks: @escaping () async -> Bool) {
        guard !looking else { return }
        looking = true
        Task {
            unreadable = await !asks()
            looking = false
        }
    }
}

/// Bring a pal. While this is up it watches who opens, joins and says yes, and you high-five when someone does.
private struct DuoStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var addingByCode = false
    @OuroKeptState private var anotherWay = false

    var body: some View {
        VStack(spacing: 20) {
            if let pal = model.pals.last {
                DuoGreeting(pal: pal, asks: !model.pushAsked)
                if model.inviteList.contains(where: { $0.status != .pals }) { invited }
            } else {
                PalArt(pose: .stand, height: model.requests.isEmpty && !waiting ? 130 : 90, alive: true)
                Text(waiting ? "Your invites are out" : "Who's your number two?").stepTitle().accessibilityIdentifier("duo.title")
                PushAskCard()
                ForEach(model.requests) { person in
                    PoopalzCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(person.name) invited you").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa)
                                if let handle = person.handle { Text("@\(handle)").font(.poopalz(.footnote, weight: .medium)).foregroundStyle(Palette.muted) }
                            }
                            Spacer(minLength: 8)
                            OuroButton("Be pals", shape: .pill, action: { accept(person) })
                                .accessibilityLabel("Be pals with \(person.name)")
                                .accessibilityIdentifier("duo.accept")
                        }
                    }
                }
                Text(waiting ? "Here's where everyone's at. It updates by itself." : "One pal is all you need. Pick someone who'll laugh.").stepWords()
                if let error = model.stepError { OuroBanner(error, tone: .destructive) }
                if waiting {
                    invited
                    VStack(spacing: 10) {
                        OuroButton("Start logging while you wait", size: .lg, shape: .pill, fullWidth: true) { model.finishOnboarding() }
                            .accessibilityIdentifier("duo.solo")
                        small("Your invites stay open. You'll find them in My Pals.")
                    }
                }
                if let account = model.account { InviteButtons(account: account, more: waiting, link: false) }
                VStack(spacing: 0) {
                    if anotherWay, let account = model.account {
                        ShareMyLink(account: account)
                        OuroButton("Type their handle or code", variant: .plain) { addingByCode = true }
                            .accessibilityIdentifier("duo.code")
                    } else {
                        OuroButton("Another way", variant: .plain) { anotherWay = true }
                            .accessibilityIdentifier("duo.another")
                    }
                    if !waiting {
                        OuroButton("Go solo for now", variant: .plain) { model.finishOnboarding() }
                            .accessibilityIdentifier("duo.solo")
                        small("You can invite pals any time.")
                    }
                }
                // The App Store and TestFlight don't pass an invite on, and one can't always be matched to who signed up.
                if !waiting, model.requests.isEmpty { small("Did a pal invite you? Tap the link in their text again and you're pals.") }
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.6), value: model.pals.isEmpty)
        .sensoryFeedback(.success, trigger: model.pals.isEmpty)
        .ouroFoldSheet(isPresented: $addingByCode, surface: Palette.cream, closeLabel: nil) { AddPalSheet() }
        // Tapping an invite closes it. An answer that comes later doesn't, or what you've typed since would go.
        .onChange(of: model.visit) { addingByCode = false }
        .task {
            while !Task.isCancelled {
                await model.refreshPals()
                try? await Task.sleep(for: .seconds(model.pals.isEmpty ? 3 : 10))
            }
        }
    }

    private var waiting: Bool { !model.inviteList.isEmpty }
    private var invited: some View { InvitedList().clipShape(.rect(cornerRadius: 26, style: .continuous)) }

    private func small(_ words: String) -> some View {
        Text(words)
            .font(.poopalz(.footnote, weight: .regular))
            .foregroundStyle(Palette.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func accept(_ person: Pal) {
        Task { do { try await model.answer(person, yes: true) } catch { toast(error.localizedDescription, tone: .destructive) } }
    }
}

/// The high-five, and the moment to ask whoever hasn't been asked: there's a pal to hear about now.
private struct DuoGreeting: View {
    @Environment(AppModel.self) private var model
    let pal: Pal
    /// Decided once, so the page holds still while iOS asks its own question.
    @State private var asks: Bool

    init(pal: Pal, asks: Bool) {
        self.pal = pal
        _asks = State(initialValue: asks)
    }

    var body: some View {
        PalArt(pose: .highFive, height: 150, alive: true)
            .transition(.scale(scale: 0.4).combined(with: .opacity))
        Text("You and \(pal.name) are a duo!").stepTitle().accessibilityIdentifier("duo.title")
        if asks {
            Text(PushAsk.drops(pal.name).question)
                .font(.poopalz(.headline))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("push.question")
            PushAskButtons(model: model) { model.finishOnboarding() }
        } else {
            Text("Drop one and they'll know. They drop one, you'll know.").stepWords()
            OuroButton("Let's go", size: .lg, shape: .pill, fullWidth: true, haptic: .finished) { model.finishOnboarding() }
                .accessibilityIdentifier("duo.continue")
        }
    }
}

extension Text {
    func stepTitle(_ size: Font.TextStyle = .title2) -> some View {
        font(.poopalz(size))
            .foregroundStyle(Palette.cocoa)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    func stepWords() -> some View {
        font(.poopalz(.body, weight: .regular))
            .foregroundStyle(Palette.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// His wordmark (`Wordmark` in the asset catalog), or the name in his Avenir if the image is ever missing.
struct Wordmark: View {
    var body: some View {
        Group {
            if UIImage(named: "Wordmark") != nil {
                Image("Wordmark").resizable().scaledToFit()
            } else {
                Text("Poopalz").font(.poopalz(.largeTitle, weight: .heavy)).foregroundStyle(Palette.accent)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Poopalz")
    }
}
