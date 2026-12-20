import SwiftUI
import PoopalzCore

@main
struct PoopalzApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Poopalz").font(.largeTitle.bold())
            Text("Because sharing is caring.").foregroundStyle(.secondary)
            Text(PooType.allCases.map(\.emoji).joined(separator: " "))
        }
        .padding()
    }
}
