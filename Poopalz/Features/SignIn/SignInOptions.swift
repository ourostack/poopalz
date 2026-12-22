import AccountKit
import AuthenticationServices
import OuroHX
import SwiftUI

/// Sign in with Apple, then an emailed link, with every state between: waiting, sent, resend, and what went wrong.
/// Apple comes first and full width, above every other way in (App Review guideline 4.8).
struct SignInOptions: View {
    let apple: @MainActor (AccountAppleCredential) async throws -> Void
    let emailLink: @MainActor (String) async throws -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var nonce: String?
    @State private var email = ""
    @State private var emailError: String?
    @State private var failure: String?
    @State private var sentTo: String?
    @State private var busy: Step?
    @State private var canResend = false

    private enum Step { case apple, email }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let failure {
                OuroBanner(failure, tone: .destructive)
                    .accessibilityIdentifier("signin.failure")
            }
            if let sentTo { sent(to: sentTo) } else { choices }
        }
        .disabled(busy != nil)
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

        OuroTextField("Email", text: $email, placeholder: "you@example.com", error: emailError, type: .email, onSubmit: send)
            .onChange(of: email) { emailError = nil }
            .accessibilityIdentifier("signin.email")
        OuroButton("Email me a link", variant: .outline, size: .lg, shape: .pill, fullWidth: true, loading: busy == .email, action: send)
            .accessibilityIdentifier("signin.sendLink")
    }

    @ViewBuilder private func sent(to address: String) -> some View {
        VStack(spacing: 6) {
            Text("Check your email").font(.poopalz(.title3)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
            Text("We sent a link to \(address). Open it on this phone and you're in.")
                .font(.poopalz(.body, weight: .regular))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("signin.sent")
        .task(id: canResend) {
            guard !canResend else { return }
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { canResend = true }
        }
        OuroButton("Send it again", variant: .outline, size: .lg, shape: .pill, fullWidth: true, loading: busy == .email, action: send)
            .disabled(!canResend)
            .accessibilityIdentifier("signin.resend")
        OuroButton("Use another way", variant: .plain, size: .lg, shape: .pill, fullWidth: true) {
            sentTo = nil
            failure = nil
        }
        .accessibilityIdentifier("signin.back")
    }

    private func send() {
        guard busy == nil else { return }
        guard let address = AccountEmailLink.cleanAddress(email) else {
            emailError = "That doesn't look like an email address."
            return
        }
        emailError = nil
        run(.email) {
            try await emailLink(address)
            sentTo = address
            canResend = false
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
