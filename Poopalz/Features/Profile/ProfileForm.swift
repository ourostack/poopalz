import OuroHX
import PoopalzCore
import SwiftUI
import UIKit

/// Your name and handle, with a live check that the handle is free. First run and "Edit profile" both use it.
struct ProfileForm: View {
    @Environment(AppModel.self) private var model
    @OuroKeptState private var name: String
    @OuroKeptState private var handle: String
    let saveLabel: String
    /// "Let pals find me", when you're joining.
    let findable: Binding<Bool>?
    /// Closes up the gaps, where the keyboard leaves little room.
    let tight: Bool
    /// Scrolls the page, clear of the keyboard, when you're joining: to `saveID`, unless `Typing` says that hides too much.
    let reveal: (Typing) -> Void
    let save: (_ name: String, _ handle: String) async throws -> Void

    private enum Check: Equatable {
        case idle, checking, free
        case problem(String, suggestion: String?)
    }

    @State private var check: Check = .idle
    @State private var handleEdited = false
    @OuroKeptState private var error: String? = nil
    @OuroKeptState private var saving = false
    @FocusState private var focused: Field?
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var height: CGFloat = 0
    static let saveID = "profile.save", nameID = "profile.name"
    /// Where you are in the form when it asks to be scrolled.
    struct Typing {
        let inName: Bool
        /// There's a name in it already.
        let started: Bool
        let formHeight: CGFloat
    }
    private enum Field { case name, handle }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanHandle: String { Handle.clean(handle) }
    private var nameProblem: String? { cleanName.count > 24 ? "Keep it to 24 characters." : nil }
    private var ready: Bool {
        guard !cleanName.isEmpty, nameProblem == nil, Handle.problem(cleanHandle) == nil else { return false }
        if case .problem = check { return false }
        return check != .checking
    }

    init(name: String, handle: String, saveLabel: String, findable: Binding<Bool>? = nil, tight: Bool = false, reveal: @escaping (Typing) -> Void = { _ in }, save: @escaping (_ name: String, _ handle: String) async throws -> Void) {
        _name = OuroKeptState(wrappedValue: name)
        _handle = OuroKeptState(wrappedValue: handle)
        self.saveLabel = saveLabel
        self.findable = findable
        self.tight = tight
        self.reveal = reveal
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 10 : 16) {
            OuroTextField("Name", text: $name, placeholder: "What your pals call you", error: nameProblem) { focused = .handle }
                .focused($focused, equals: .name)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("profile.name")
                .id(Self.nameID)
            VStack(alignment: .leading, spacing: tight ? 4 : 8) {
                OuroTextField("Handle", text: $handle, placeholder: "Like turd_ferguson", error: handleProblem) { if sawTheSwitch { submit() } else { focused = nil } }
                    .focused($focused, equals: .handle)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("profile.handle")
                status
            }
            if let findable { FindableSwitch(isOn: findable, by: model.foundBy) }
            if let error { OuroBanner(error, tone: .destructive) }
            OuroButton(saveLabel, size: .lg, shape: .pill, fullWidth: true, loading: saving, haptic: .finished, action: submit)
                .disabled(!ready)
                .accessibilityIdentifier("profile.save")
                // Not flush with the keyboard.
                .padding(.bottom, findable == nil ? 0 : tight ? 4 : 12)
                .id(Self.saveID)
        }
        // While you type, the switch and the button show under what you're typing in, if the words are small enough.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in revealIfItFits() }
        .onChange(of: focused) { revealIfItFits() }
        .onChange(of: check) { revealIfItFits() }
        // A problem under a field makes the form taller. Scrolling waits for the new height: read where it's set, it can still be the old one.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        .onChange(of: height) { revealIfItFits() }
        .onAppear { if cleanName.isEmpty { focused = .name } }
        .onChange(of: name) {
            // Until you type your own, the handle follows your name.
            if !handleEdited, model.account == nil { handle = Handle.suggestion(from: name) }
        }
        .onChange(of: handle) { if focused == .handle { handleEdited = true } }
        .task(id: cleanHandle) { await checkHandle() }
        .sensoryFeedback(.success, trigger: check) { $1 == .free }
    }

    /// The keyboard's return key joins you only where the switch showed above it. In very large text it only puts the keyboard away.
    private var sawTheSwitch: Bool { findable == nil || !textSize.isAccessibilitySize }

    private func revealIfItFits() {
        guard findable != nil, let focused, focused == .handle ? !textSize.isAccessibilitySize : textSize <= .xLarge else { return }
        withAnimation(.smooth) { reveal(Typing(inName: focused == .name, started: !cleanName.isEmpty, formHeight: height)) }
    }

    private var handleProblem: String? {
        if case .problem(let words, _) = check { words } else { nil }
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            switch check {
            case .idle:
                Text("How pals know it's you. Change it any time.")
            case .checking:
                ProgressView().controlSize(.mini)
                Text("Checking @\(cleanHandle)")
            case .free:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.teal)
                Text("@\(cleanHandle) is yours if you want it")
            case .problem(_, let suggestion):
                if let suggestion {
                    OuroButton("Use @\(suggestion)", variant: .soft, size: .sm, shape: .pill) { handle = suggestion }
                        .accessibilityIdentifier("profile.suggestion")
                }
            }
        }
        .font(.poopalz(.footnote, weight: .medium))
        .foregroundStyle(Palette.muted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.status")
    }

    private func checkHandle() async {
        let handle = cleanHandle
        if handle.isEmpty || handle == model.account?.handle { return check = .idle }
        if let problem = Handle.problem(handle) {
            // Give you a moment to finish typing before saying it's wrong.
            check = .idle
            guard (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            return check = .problem(problem, suggestion: nil)
        }
        check = .checking
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let answer = try? await model.api.checkHandle(handle)
        guard !Task.isCancelled else { return }
        // No answer isn't a no: saving asks again.
        guard let answer else { return check = .idle }
        check = answer.available ? .free : .problem(answer.reason ?? "@\(handle) is taken.", suggestion: answer.suggestion)
    }

    private func submit() {
        guard ready, !saving else { return }
        focused = nil
        // Held here, as a fold before the answer comes builds this view again.
        let (saving, failure) = ($saving, $error)
        saving.wrappedValue = true
        failure.wrappedValue = nil
        Task {
            defer { saving.wrappedValue = false }
            do {
                try await save(cleanName, cleanHandle)
            } catch let problem as PoopalzServiceError where problem.isAboutHandle {
                let suggestion = try? await model.api.checkHandle(cleanHandle).suggestion
                check = .problem(problem.localizedDescription, suggestion: suggestion ?? nil)
            } catch { failure.wrappedValue = error.localizedDescription }
        }
    }
}
