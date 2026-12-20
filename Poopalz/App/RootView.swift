import OuroHX
import PoopalzCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Palette.cream.ignoresSafeArea()
            if model.isOnboarded {
                MainTabs()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: model.isOnboarded)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, model.isOnboarded else { return }
            Task {
                await model.flushOutbox(force: true)
                await model.refreshFeed()
                await model.refreshPals()
            }
        }
        .task {
            guard model.isOnboarded else { return }
            await model.flushOutbox(force: true)
            await model.registerForPushIfAllowed()
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model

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
    }
}
