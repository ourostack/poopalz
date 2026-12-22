import OuroHX
import SwiftUI
import UIKit

/// Poopalz's colours, from Ari's 2019 redesign (`brand/original/palette.json`): his browns on cream, his green, sage,
/// teal, olive and mustard rows, and his wheel ramp. Dark mode keeps his browns on cocoa. The catalog's colour sets
/// have no dark variant, so the cream, cocoa and text colours are set here with his light values.
enum Palette {
    static let cream = dynamic(light: 0xFCF5EB, dark: 0x1E140E)
    static let cocoa = dynamic(light: 0x441400, dark: 0xF7EAD7)
    static let caramel = dynamic(light: 0x9B6C47, dark: 0xD9A272)
    /// Brown by day, caramel by night: text, tint and outlines.
    static let accent = dynamic(light: 0x71421D, dark: 0xD9A272)
    /// His top-bar and button brown, the same in both schemes.
    static let brown = named("AccentColor", fallback: 0x71421D)
    /// His segmented-control track.
    static let sand = dynamic(light: 0xE7E0D5, dark: 0x3A2A1F)
    /// A raised surface: cards and sheets.
    static let card = dynamic(light: 0xFFFAF3, dark: 0x2A1C13)
    static let muted = dynamic(light: 0x7A5A44, dark: 0xC9AE92)
    static let line = dynamic(light: 0xE7DCCB, dark: 0x4A3526)
    /// His teal: the wheel's centre and a friendly accent.
    static let teal = named("WheelCentre", fallback: 0x61AFAE)
    /// His green, for "yes" and success.
    static let green = named("Row1", fallback: 0x4EAC63)

    /// His 2019 friend-row colours, which rows cycle through: green, sage, teal, charcoal olive, mustard olive.
    static let rows: [Color] = [
        named("Row1", fallback: 0x4EAC63), named("Row2", fallback: 0x6B8166), named("Row3", fallback: 0x61AFAE),
        named("Row4", fallback: 0x51554D), named("Row5", fallback: 0x9C9B00),
    ]

    static func row(_ index: Int) -> Color { rows[((index % rows.count) + rows.count) % rows.count] }

    /// His wheel: one colour per `PooType`, in `PooType.allCases` order (palette.json `wheel`).
    static let wheel: [UInt32] = [
        0x9C9A1E, 0x8F9D24, 0x83A02D, 0x77A23A, 0x6AA547, 0x5EA856, 0x57A65F,
        0x569A5B, 0x5B884F, 0x607644, 0x656538, 0x6A542C, 0x704221,
    ]

    private static func named(_ name: String, fallback: UInt32) -> Color {
        if let color = UIColor(named: name) { return Color(uiColor: color) }
        return Color(hex: fallback)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

extension OuroTheme {
    /// Ouro HX's Coral, warmed into Ari's browns and creams in both schemes, with his Avenir for headings.
    static let poopalz: OuroTheme = {
        let base = OuroTokens.theme(.coral)
        let light = base.light.poopalz(
            background: 0xFCF5EB, foreground: 0x441400, card: 0xFFFAF3, primary: 0x71421D, primaryForeground: 0xFCF5EB,
            secondary: 0xE7E0D5, secondaryForeground: 0x441400, muted: 0xF1E8DA, mutedForeground: 0x7A5A44,
            accent: 0xEDE3D3, accentForeground: 0x441400, border: 0xE7DCCB, input: 0xD9CBB6, ring: 0x61AFAE)
        let dark = base.dark.poopalz(
            background: 0x1E140E, foreground: 0xF7EAD7, card: 0x2A1C13, primary: 0xD9A272, primaryForeground: 0x24160D,
            secondary: 0x36251A, secondaryForeground: 0xF7EAD7, muted: 0x33241A, mutedForeground: 0xC9AE92,
            accent: 0x3F2B1E, accentForeground: 0xF7EAD7, border: 0x4A3526, input: 0x5A4230, ring: 0xD9A272)
        return OuroTheme(name: base.name, light: light, dark: dark, radius: base.radius, extras: base.extras,
                         heading: ["Avenir Next", "Avenir", "ui-rounded", "system-ui", "sans-serif"],
                         controlRadius: 9999)
    }()
}

extension OuroColors {
    // swiftlint:disable:next function_parameter_count
    func poopalz(background: UInt32, foreground: UInt32, card: UInt32, primary: UInt32, primaryForeground: UInt32,
                 secondary: UInt32, secondaryForeground: UInt32, muted: UInt32, mutedForeground: UInt32,
                 accent: UInt32, accentForeground: UInt32, border: UInt32, input: UInt32, ring: UInt32) -> OuroColors {
        let c = { (hex: UInt32) in Color(hex: hex) }
        return OuroColors(
            background: c(background), foreground: c(foreground), card: c(card), cardForeground: c(foreground),
            popover: c(card), popoverForeground: c(foreground), primary: c(primary), primaryForeground: c(primaryForeground),
            secondary: c(secondary), secondaryForeground: c(secondaryForeground), muted: c(muted), mutedForeground: c(mutedForeground),
            accent: c(accent), accentForeground: c(accentForeground), destructive: destructive, destructiveForeground: destructiveForeground,
            border: c(border), input: c(input), ring: c(ring), success: success, successForeground: successForeground,
            warning: warning, warningForeground: warningForeground, chart1: chart1, chart2: chart2, chart3: chart3, chart4: chart4,
            chart5: chart5, avatar1: avatar1, avatar2: avatar2, avatar3: avatar3, avatar4: avatar4, avatar5: avatar5, avatar6: avatar6,
            avatar7: avatar7, avatar8: avatar8, sidebar: c(background), sidebarForeground: c(foreground), sidebarPrimary: c(primary),
            sidebarPrimaryForeground: c(primaryForeground), sidebarAccent: c(accent), sidebarAccentForeground: c(accentForeground),
            sidebarBorder: c(border), sidebarRing: c(ring))
    }
}

/// Avenir Next: the modern cut of the Avenir Ari set his 2019 screens in (Heavy titles, Medium names, Book copy).
/// Built into iOS, and it scales with Dynamic Type.
extension Font {
    static func poopalz(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .custom(AvenirNext.face(weight), size: AvenirNext.size(style), relativeTo: style)
    }

    /// A fixed size that still scales with Dynamic Type from `style`.
    static func poopalz(size: CGFloat, weight: Font.Weight = .bold, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(AvenirNext.face(weight), size: size, relativeTo: style)
    }
}

enum AvenirNext {
    static func face(_ weight: Font.Weight) -> String {
        switch weight {
        case .black, .heavy: "AvenirNext-Heavy"
        case .bold: "AvenirNext-Bold"
        case .semibold: "AvenirNext-DemiBold"
        case .medium: "AvenirNext-Medium"
        case .ultraLight, .thin, .light: "AvenirNext-UltraLight"
        default: "AvenirNext-Regular"
        }
    }

    /// The text style's size at the default Dynamic Type setting.
    static func size(_ style: Font.TextStyle) -> CGFloat {
        let uiStyle: UIFont.TextStyle = switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
        return UIFont.preferredFont(forTextStyle: uiStyle, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
    }
}

/// A warm card surface used across the app.
struct PoopalzCard<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background((tint ?? Palette.card), in: .rect(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

extension View {
    /// Ouro's confirm dialog, saying why in place when the action fails.
    func poopalzConfirm(_ title: String, isPresented: Binding<Bool>, description: String? = nil, confirmLabel: String, tone: OuroTone = .primary,
                        onConfirm: @escaping () async throws -> Void) -> some View {
        modifier(PoopalzConfirm(title: title, isPresented: isPresented, words: description, confirmLabel: confirmLabel, tone: tone, onConfirm: onConfirm))
    }
}

private struct PoopalzConfirm: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let words: String?
    let confirmLabel: String
    let tone: OuroTone
    let onConfirm: () async throws -> Void
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .ouroConfirmDialog(title, isPresented: $isPresented, description: failure ?? words, confirmLabel: confirmLabel, tone: tone) {
                do { try await onConfirm() } catch {
                    failure = error.localizedDescription
                    throw error
                }
            }
            .onChange(of: isPresented) { if isPresented { failure = nil } }
    }
}
