import SwiftUI
import UIKit

/// Ari's pals, from the asset catalog (his 2016 logo pals, as vectors). If an image is ever missing, a stand-in made of
/// the system font's 💩 (text, never an image).
/// The poses come from the pal rig (`brand/rig`): his pal, posed at the joints. Every single pal shares one
/// 348 x 300 frame, so swapping one pose for another never shifts the layout.
enum PalPose: String, CaseIterable {
    case stand = "PoseStand"
    case wave = "PoseWave"
    case cheer = "PoseCheer"
    case sleepy = "PoseSleepy"
    case point = "PosePoint"
    case send = "PoseSend"
    case proud = "PoseProud"
    case oh = "PoseOh"
    case highFive = "PoseHighFive"

    /// The high-five art's width over its height (`PoseHighFive.svg` is 498x275 pt), to size it by width.
    static let highFiveAspect: CGFloat = 498.0 / 275.0

    var standIn: String {
        switch self {
        case .stand: "💩"
        case .wave: "💩👋"
        case .highFive: "💩🙌💩"
        case .sleepy: "💩💤"
        case .cheer: "💩🎉"
        case .point: "💩👉"
        case .send: "💩📨"
        case .proud: "💩✨"
        case .oh: "💩❗"
        }
    }
}

struct PalArt: View {
    let pose: PalPose
    var height: CGFloat = 160
    /// A gentle idle bob and sway, so the pals feel alive. Off with Reduce Motion.
    var alive = false

    var body: some View {
        art.modifier(PalIdle(on: alive))
    }

    private var art: some View {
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

/// The pals' idle life: a slow bob with a little sway, like they're bouncing on their stick legs.
struct PalIdle: ViewModifier {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if on && !reduceMotion {
            content.phaseAnimator([false, true]) { view, up in
                view
                    .offset(y: up ? -5 : 3)
                    .rotationEffect(.degrees(up ? 1.5 : -1.5), anchor: .bottom)
                    .scaleEffect(x: up ? 0.985 : 1.015, y: up ? 1.02 : 0.98, anchor: .bottom)
            } animation: { _ in .easeInOut(duration: 1.1) }
        } else {
            content
        }
    }
}

/// An empty state with a pal: Ouro HX's empty-state words under the art.
struct PalEmptyState<Action: View>: View {
    let pose: PalPose
    let title: String
    let message: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 14) {
            PalArt(pose: pose, height: 140, alive: true)
            Text(title)
                .font(.poopalz(.title3))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.poopalz(.body, weight: .regular))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            action
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension PalEmptyState where Action == EmptyView {
    init(pose: PalPose, title: String, message: String) {
        self.init(pose: pose, title: title, message: message) { EmptyView() }
    }
}
