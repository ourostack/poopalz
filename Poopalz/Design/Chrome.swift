import OuroHX
import SwiftUI
import UIKit

// Ari's 2019 chrome: the brown top bar, his "+" and his line glyphs
// (brand/original/svg: add-button, chevron, magnifier, close).

/// A main screen: its own navigation stack. Each page in it wears ``SwiftUICore/View/poopalzTopBar(_:)``.
struct PoopalzStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack { content }
            // iOS fills the Back button with this. The bar is always dark, where the accent is orange and hid the arrow.
            .tint(Palette.brown)
    }
}

/// His brown, carried down any side iOS keeps for itself.
///
/// The iPhone Duo puts the clock and the tab rail down the right side, on the cover and on the open right page. A
/// scroll view's colours reach under them, so the top bar ended halfway down the clock and every row ran under the
/// tabs. The brown meets the top bar there and reads as one frame. An ordinary iPhone, upright, has no such side and
/// is drawn as it was.
///
/// It's drawn on the page, not over the stack: with the Duo open the right page's Back button is in that side, and the
/// brown hid it.
private struct BrownSides: View {
    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets
            let height = proxy.size.height + safe.top + safe.bottom
            if safe.leading > 0 || safe.trailing > 0 {
                ZStack(alignment: .topLeading) {
                    Palette.brown.frame(width: safe.leading, height: height)
                        .offset(x: -safe.leading, y: -safe.top)
                    Palette.brown.frame(width: safe.trailing, height: height)
                        .offset(x: proxy.size.width, y: -safe.top)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// His brown top bar with the title in cream Avenir Heavy. Use inside a ``PoopalzStack``.
    ///
    /// The brown also fills everything above the page, under the bar: on the iPhone Duo's cover the bar hangs 14 points
    /// below the screen's top edge, and the page showed through above it.
    func poopalzTopBar(_ title: String) -> some View {
        overlay(alignment: .top) {
            Color.clear.frame(height: 0)
                .background(Palette.brown, ignoresSafeAreaEdges: [.top, .horizontal])
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
            .overlay { BrownSides() }
            .tint(Palette.accent)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.poopalz(.title3, weight: .heavy))
                        .foregroundStyle(Color(hex: 0xFCF5EB))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .toolbarBackground(Palette.brown, for: .navigationBar)
            .toolbarBackground(backTry == 5 ? .hidden : .visible, for: .navigationBar)
            .toolbarColorScheme(backTry == 4 ? .light : .dark, for: .navigationBar)
            .background { NavReach() }
            .modifier(OwnBack(on: title == "Settings" && (backTry == 1 || backTry == 2)))
            // iOS picks the clock's colour from the rows passing behind the brown, so on a shut iPhone Duo it went black.
            .scrollEdgeEffectHidden(true, for: .top)
    }
}

/// His square-ended "+" (the `Rectangle 133` layer): 59 long and 10.4 thick on his 172 grid.
struct PlusGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let bar = side * 10.367 / 59.257
        let x = rect.midX - side / 2
        let y = rect.midY - side / 2
        var path = Path()
        path.addRect(CGRect(x: x, y: rect.midY - bar / 2, width: side, height: bar))
        path.addRect(CGRect(x: rect.midX - bar / 2, y: y, width: bar, height: side))
        return path
    }
}

/// His "+" in the brown bar. It was a quarter circle in the bottom corner, where it sat on whichever row was under it.
struct AddButton: View {
    let label: String
    let action: () -> Void

    @State private var pressed = 0

    var body: some View {
        Button {
            pressed += 1
            action()
        } label: {
            PlusGlyph()
                .fill(Color(hex: 0xFCF5EB))
                .frame(width: 22, height: 22)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel(label)
        .sensoryFeedback(.impact(weight: .medium), trigger: pressed)
    }
}

/// His close mark in a sheet's top corner. Pass the sheet `closeLabel: nil`, or a book's page draws a second one.
struct SheetCloseButton: View {
    let id: String
    @Environment(\.ouroFoldSheetClose) private var close

    var body: some View {
        Button { close() } label: {
            Glyph(kind: .close, size: 22, color: Palette.accent)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel("Close")
        .accessibilityIdentifier(id)
    }
}

/// His chevron, magnifier and close: one 2.4 stroke on a 28 grid with round caps.
struct LineGlyph: Shape {
    enum Kind { case chevronLeft, chevronRight, magnifier, close }
    var kind: Kind

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 28
        let o = CGPoint(x: rect.midX - 14 * s, y: rect.midY - 14 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        switch kind {
        case .chevronLeft:
            path.move(to: p(18.4, 5.5)); path.addLine(to: p(9.6, 14)); path.addLine(to: p(18.4, 22.5))
        case .chevronRight:
            path.move(to: p(9.6, 5.5)); path.addLine(to: p(18.4, 14)); path.addLine(to: p(9.6, 22.5))
        case .magnifier:
            path.addEllipse(in: CGRect(origin: p(4.8, 4.8), size: CGSize(width: 14.4 * s, height: 14.4 * s)))
            path.move(to: p(17.3, 17.3)); path.addLine(to: p(23, 23))
        case .close:
            path.move(to: p(7, 7)); path.addLine(to: p(21, 21))
            path.move(to: p(21, 7)); path.addLine(to: p(7, 21))
        }
        return path
    }
}

struct Glyph: View {
    let kind: LineGlyph.Kind
    var size: CGFloat = 22
    var color: Color = Palette.accent

    var body: some View {
        LineGlyph(kind: kind)
            .stroke(color, style: StrokeStyle(lineWidth: 2.4 * size / 28, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// White text on his row colours gets a soft shade so it stays readable on the lighter green and teal.
extension View {
    func onRowColour() -> some View {
        foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
    }
}

/// THROWAWAY: what changes the glass behind Back, and does a swipe still go back?
@MainActor let backTry = UserDefaults.standard.integer(forKey: "PoopalzBack")

struct OwnBack: ViewModifier {
    let on: Bool
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        if on {
            content.navigationBarBackButtonHidden().toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward").font(.system(size: 20, weight: .heavy)).foregroundStyle(Color(hex: 0xFCF5EB)).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityLabel("Back")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        } else { content }
    }
}

struct NavReach: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Reach { Reach() }
    func updateUIViewController(_ reach: Reach, context: Context) {}
    final class Reach: UIViewController, UIGestureRecognizerDelegate {
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reach() }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); reach() }
        func reach() {
            guard let nav = navigationController else { return }
            if backTry == 3 {
                for page in nav.viewControllers where page.navigationItem.backBarButtonItem?.hidesSharedBackground != true {
                    let item = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
                    item.hidesSharedBackground = true
                    item.tintColor = UIColor(Color(hex: 0xFCF5EB))
                    page.navigationItem.backBarButtonItem = item
                }
            }
            if backTry == 2 {
                nav.interactivePopGestureRecognizer?.isEnabled = true
                nav.interactivePopGestureRecognizer?.delegate = self
            }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
    }
}
