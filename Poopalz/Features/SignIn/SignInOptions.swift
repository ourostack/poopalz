import AccountKit
import AuthenticationServices
import OuroHX
import SwiftUI

/// Sign in with Apple, or one field for a phone number or an email that gets a code, with every state between: waiting,
/// sent, resend, and what went wrong.
/// Apple comes first and full width, above every other way in (App Review guideline 4.8).
struct SignInOptions: View {
    /// A code is on its way, so the page is only about that: the number pad covers whatever is under the box.
    @Binding var codeSent: Bool
    let apple: @MainActor (AccountAppleCredential) async throws -> Void
    let sendCode: @MainActor (AccountContact) async throws -> Void
    let useCode: @MainActor (String) async throws -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var nonce: String?
    @State private var typed = ""
    @State private var typedError: String?
    @State private var code = ""
    @State private var failure: String?
    @State private var sentTo: AccountContact?
    @State private var busy: Step?
    /// When the code last went. Another can go half a minute later.
    @State private var sentAt = Date.distantPast
    @FocusState private var codeFocused: Bool

    private enum Step { case apple, send, code }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let failure {
                OuroBanner(failure, tone: .destructive)
                    .accessibilityIdentifier("signin.failure")
            }
            if let sentTo { sent(to: sentTo) } else { choices }
        }
        .disabled(busy != nil)
        .onChange(of: sentTo != nil, initial: true) { codeSent = sentTo != nil }
    }

    @ViewBuilder private var choices: some View {
        SignInWithAppleButton(.continue) { request in
            let raw = AccountAppleNonce.random()
            nonce = raw
            failure = nil
            request.requestedScopes = [.fullName, .email]
            request.nonce = AccountAppleNonce.sha256(raw)
        } onCompletion: { result in
            Task { await finishApple(result) }
        }
        .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
        .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
        .clipShape(Capsule(style: .continuous))
        // Apple's button takes its style once, so a scheme change needs a new one.
        .id(scheme)
        .accessibilityIdentifier("signin.apple")

        OuroTextField("Phone number or email", text: $typed, placeholder: "(555) 010-0123 or you@example.com", error: typedError, type: .email, onSubmit: send)
            .onChange(of: typed) { typedError = nil }
            .accessibilityIdentifier("signin.contact")
        OuroButton(sendLabel, variant: .outline, size: .lg, shape: .pill, fullWidth: true, loading: busy == .send, action: send)
            .accessibilityIdentifier("signin.send")
    }

    /// Says which way the code will come as soon as it's clear.
    private var sendLabel: String {
        switch AccountContact(typed) {
        case .phone: "Text me a code"
        case .email: "Email me a code"
        case nil: "Send me a code"
        }
    }

    @ViewBuilder private func sent(to contact: AccountContact) -> some View {
        let texted = if case .phone = contact { true } else { false }
        VStack(spacing: 6) {
            Text(texted ? "Check your texts" : "Check your email").stepTitle()
            Text(texted ? "We texted a code to \(contact.formatted)." : "We sent a code to \(contact.formatted). Type it here, or tap the link in the email on this phone.")
                .stepWords()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("signin.sent")
        // Dashes, because the kit draws its example as dark as other fields' and zeros would look like a code already typed.
        OuroOtpField("Six-digit code", text: $code, length: AccountCode.length, placeholder: "––––––", hideLabel: true, onValueComplete: use)
            .focused($codeFocused)
            .accessibilityIdentifier("signin.code")
            .onAppear { codeFocused = true }
        TimelineView(.periodic(from: sentAt, by: 1)) { time in
            let wait = Int((30 - time.date.timeIntervalSince(sentAt)).rounded(.up))
            OuroButton(wait > 0 ? "Send it again in \(wait)s" : "Send it again", variant: .outline, size: .lg, shape: .pill, fullWidth: true, loading: busy == .send, action: send)
                .monospacedDigit()
                .disabled(wait > 0)
                .accessibilityIdentifier("signin.resend")
        }
        OuroButton("Use another way", variant: .plain, size: .lg, shape: .pill, fullWidth: true) {
            sentTo = nil
            failure = nil
        }
        .accessibilityIdentifier("signin.back")
    }

    private func send() {
        guard busy == nil else { return }
        guard let contact = AccountContact(typed) else {
            typedError = "That doesn't look like a phone number or an email address."
            return
        }
        typedError = nil
        code = ""
        run(.send) {
            defer { Task { codeFocused = true } }
            try await sendCode(contact)
            sentTo = contact
            sentAt = .now
        }
    }

    private func use(_ digits: String) {
        guard busy == nil else { return }
        run(.code) {
            do { try await useCode(digits) } catch {
                // Ready for another go: the field was off while this one was checked.
                code = ""
                Task { codeFocused = true }
                throw error
            }
        }
    }

    private func finishApple(_ result: Result<ASAuthorization, any Error>) async {
        let raw = nonce
        nonce = nil
        do {
            let credential = try AccountAppleCredential(result.get(), rawNonce: raw)
            run(.apple) { try await apple(credential) }
        } catch let error as ASAuthorizationError where error.code == .canceled {
            // They changed their mind: nothing to say.
        } catch {
            failure = "Apple didn't finish that sign-in. Try again."
        }
    }

    private func run(_ step: Step, _ work: @escaping @MainActor () async throws -> Void) {
        busy = step
        failure = nil
        Task {
            defer { busy = nil }
            do { try await work() } catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}
