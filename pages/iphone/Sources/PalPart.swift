import OuroA2UI
import SwiftUI

/// `App.Pal` in pages/parts/App.Pal.json, as Poopalz/Design/PalArt.swift draws it, from the same pictures.
struct PalPart: View {
    let part: OuroScreenPartContent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Read so that turning the phone looks at the room again.
    @Environment(\.verticalSizeClass) private var turned
    @ScaledMetric private var textSize = 1.0

    private var hasRoom: Bool {
        _ = turned
        let screen = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        return (screen?.effectiveGeometry.coordinateSpace.bounds.height ?? .infinity) / textSize >= 700
    }

    var body: some View {
        if part.node.props["givesWay"] != .bool(true) || hasRoom {
            let pose = part.node.props["pose"]?.string ?? "stand"
            let height: CGFloat = switch part.node.props["size"]?.string { case "sm": 110; case "lg": 200; default: 140 }
            Image("Pose\(pose.prefix(1).uppercased())\(pose.dropFirst())")
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .modifier(Bob(on: !reduceMotion))
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }
}

private struct Bob: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        // Two views, because an animator whose phases change doesn't start again.
        if on {
            content.phaseAnimator([false, true]) { pal, up in
                pal
                    .offset(y: up ? -5 : 3)
                    .rotationEffect(.degrees(up ? 1.5 : -1.5), anchor: .bottom)
                    .scaleEffect(x: up ? 0.985 : 1.015, y: up ? 1.02 : 0.98, anchor: .bottom)
            } animation: { _ in .easeInOut(duration: 1.1) }
        } else {
            content
        }
    }
}
