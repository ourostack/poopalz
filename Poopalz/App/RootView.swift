import OuroHX
import PoopalzCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.scenePhase) private var scenePhase

    /// Before first run ends, its duo page says so.
    private var joined: Pal? { model.isOnboarded ? model.justJoined : nil }

    /// Five seconds. In the test that looks for it, longer: a slow Mac once took all five to ask where it was.
    private static var joinedStays: OuroToastDuration {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "PoopalzJoinsAway") { return .seconds(20) }
        #endif
        return .automatic
    }

    var body: some View {
        ZStack {
            Palette.cream.ignoresSafeArea()
            if model.offersPooping {
                PoopingOfferPage()
                    .transition(.opacity)
            } else if model.isCheckingPoopingOffer {
                EmptyView()
            } else if model.isOnboarded {
                MainStage()
                    // No zoom: an open Duo's top page measured mid-zoom could keep a title bar 58 points too tall.
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
            LaunchHandoff()
        }
        .animation(.smooth(duration: 0.45), value: model.isOnboarded)
        .animation(.smooth(duration: 0.45), value: model.offersPooping)
        .sensoryFeedback(.success, trigger: joined) { $1 != nil }
        .onChange(of: joined) { _, pal in
            guard let pal else { return }
            toast("\(pal.name) joined! You're a duo 🙌", tone: .success, duration: Self.joinedStays)
            model.justJoined = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.wentAway() }
            if phase == .active { Task { await model.cameToFront() } }
        }
        // When it was already in front as this first drew, nothing changes to say so.
        .task { if scenePhase == .active, !model.isInFront { await model.cameToFront() } }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Drop", systemImage: "circle.circle", value: AppModel.Tab.wheel) {
                WheelScreen()
            }
            Tab("Feed", systemImage: "bubble.left.and.bubble.right", value: AppModel.Tab.feed) {
                FeedView()
            }
            Tab("Pals", systemImage: "person.2", value: AppModel.Tab.pals) {
                PalsView()
            }
            Tab("Me", systemImage: "person.crop.circle", value: AppModel.Tab.me) {
                MeView()
            }
        }
        .tint(Palette.accent)
        .onChange(of: scenePhase == .active && model.tooOld > 0, initial: true) { _, isNews in
            if isNews, let words = model.sayTooOld() { toast(words, tone: .warning) }
        }
    }
}

/// The launch screen's pals, drawn again at the same size and place as iOS drew them, then faded away, so the app
/// takes over from the launch screen without a jump. `UILaunchScreen` shows `LaunchArt` at its point size, centred on
/// the whole screen, on `LaunchBackground`; this does the same.
struct LaunchHandoff: View {
    @State private var gone = false
    @State private var removed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !removed {
            ZStack {
                Color("LaunchBackground")
                Image("LaunchArt")
                    .scaleEffect(gone && !reduceMotion ? 0.92 : 1)
            }
            .ignoresSafeArea()
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .milliseconds(120))
                withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.35)) { gone = true }
                try? await Task.sleep(for: .milliseconds(400))
                removed = true
            }
        }
    }
}
