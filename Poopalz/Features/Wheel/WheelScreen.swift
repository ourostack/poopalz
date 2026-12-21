import OuroHX
import PoopalzCore
import SwiftUI

/// Home: the Poo Wheel, a selector. Turn it or tap a kind to pick yours, tap the centre to send it to your pals,
/// celebrate, and (if you like) add private details. Nothing here is ever picked at random.
struct WheelScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var selection: PooType = .goodOl
    @State private var picking = false
    @State private var sending = false
    @State private var celebration: Celebration?
    @State private var detailsFor: UUID?

    struct Celebration: Identifiable, Equatable {
        let id = UUID()
        let type: PooType
        let entry: UUID
        let message: String
        let sent: Bool
    }

    var body: some View {
        NavigationStack {
            screen.poopalzTopBar(model.log.count > 0 ? "Well hello again…" : "Hi, \(model.displayName ?? "pal")!")
        }
    }

    private var screen: some View {
        ZStack {
            Palette.cream.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    PooWheel(selection: $selection) { picking = true }
                        .padding(.horizontal, 4)
                        .frame(maxWidth: 420)
                    if !model.outbox.isEmpty {
                        Label(model.outbox.count == 1 ? "1 drop waiting to tell your pals" : "\(model.outbox.count) drops waiting to tell your pals",
                              systemImage: "tray.and.arrow.up")
                            .font(.poopalz(.footnote, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                            .accessibilityIdentifier("wheel.outbox")
                    } else if model.offline {
                        Label("Offline: drops still go in your private log.", systemImage: "wifi.slash")
                            .font(.poopalz(.footnote, weight: .regular))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let celebration {
                CelebrationView(celebration: celebration) {
                    let entry = celebration.entry
                    withAnimation(.smooth) { self.celebration = nil }
                    detailsFor = entry
                } onDone: {
                    withAnimation(.smooth) { self.celebration = nil }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task { await model.refreshPals() }
        .sheet(isPresented: $picking) {
            PalPickerSheet(type: selection, pals: model.pals, sending: sending) { audience in
                send(to: audience)
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(Palette.cream)
            .presentationCornerRadius(32)
        }
        .sheet(item: Binding(get: { detailsFor.map(DetailsTarget.init) }, set: { detailsFor = $0?.id })) { target in
            DetailsSheet { bristol, notices in
                model.addDetails(to: target.id, bristol: bristol, notices: notices)
                detailsFor = nil
                toast("Saved to your private log", tone: .success, systemImage: "lock.fill")
            }
            .presentationDetents([.large])
            .presentationBackground(Palette.cream)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Pick your poo")
                .font(.poopalz(.title2, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Turn the wheel or tap a kind, then send it.")
                .font(.poopalz(.subheadline, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
        .padding(.top, 4)
    }

    private func send(to audience: Audience) {
        sending = true
        let type = selection
        Task {
            let result = await model.drop(type, to: audience)
            sending = false
            picking = false
            let message: String
            let sent: Bool
            switch result.outcome {
            case .sent(let recipients):
                sent = true
                let count = recipients ?? {
                    if case .pals(let ids) = audience { return ids.count }
                    return model.pals.count
                }()
                switch count {
                case 0: message = "Logged and posted to your feed. Invite pals to share the joy."
                case 1: message = "1 pal has been told."
                default: message = "\(count) pals have been told."
                }
            case .queued:
                sent = false
                message = AppModel.queuedWords
            case .loggedOnly(let words):
                sent = false
                message = words
            }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
                celebration = Celebration(type: type, entry: result.entry, message: message, sent: sent)
            }
        }
    }
}

private struct DetailsTarget: Identifiable { let id: UUID }
