import OuroHX
import SwiftUI
import UIKit

/// The pals, from the asset catalog. Until the art lands, a stand-in made of the system font's 💩 (text, never an image).
enum PalPose: String {
    case wave = "PalWave"
    case highFive = "PalsHighFive"
    case sleepy = "PalSleepy"
    case cheer = "PalCheer"

    var standIn: String {
        switch self {
        case .wave: "💩👋"
        case .highFive: "💩🙌💩"
        case .sleepy: "💩💤"
        case .cheer: "💩🎉"
        }
    }
}

struct PalArt: View {
    let pose: PalPose
    var height: CGFloat = 160

    var body: some View {
        Group {
            if UIImage(named: pose.rawValue) != nil {
                Image(pose.rawValue)
                    .resizable()
                    .scaledToFit()
            } else {
                Text(pose.standIn)
                    .font(.system(size: height * 0.5))
                    .minimumScaleFactor(0.3)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// An empty state with a pal: Ouro HX's empty-state words under the art.
/// An empty state with a pal in it: Ouro HX's `OuroEmptyState`, with the pal art in its media slot.
struct PalEmptyState<Action: View>: View {
    let pose: PalPose
    let title: String
    let message: String
    @ViewBuilder var action: Action

    var body: some View {
        OuroEmptyState(title, media: BobbingPal(pose: pose), description: message) { action }
    }
}

/// A pal that bobs gently while it waits (still under Reduce Motion).
private struct BobbingPal: View {
    let pose: PalPose
    @State private var bob = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PalArt(pose: pose, height: 140)
            .offset(y: bob ? -4 : 4)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: bob)
            .onAppear { bob = true }
    }
}

extension PalEmptyState where Action == EmptyView {
    init(pose: PalPose, title: String, message: String) {
        self.init(pose: pose, title: title, message: message) { EmptyView() }
    }
}
