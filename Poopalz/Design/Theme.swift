import OuroHX
import SwiftUI
import UIKit

/// Poopalz's colours: browns on cream by day, cocoa by night. Reads the asset catalog's named colours when the art
/// lands and falls back to the same values in code, so nothing goes clear before then.
enum Palette {
    static let cream = named("Cream", light: 0xFEF4E4, dark: 0x1E140E)
    static let cocoa = named("Cocoa", light: 0x3B2314, dark: 0xF7EAD7)
    static let caramel = named("Caramel", light: 0xC8874A, dark: 0xD9A272)
    /// Brown by day, caramel by night. Not read from the catalog's AccentColor, which may have no dark variant.
    static let accent = dynamic(light: 0x7A4726, dark: 0xD9A272)
    /// A raised surface: cards and sheets.
    static let card = dynamic(light: 0xFFFAF1, dark: 0x2A1C13)
    static let muted = dynamic(light: 0x7A5A44, dark: 0xC9AE92)
    static let line = dynamic(light: 0xEAD6BA, dark: 0x4A3526)

    private static func named(_ name: String, light: UInt32, dark: UInt32) -> Color {
        if let color = UIColor(named: name) { return Color(uiColor: color) }
        return dynamic(light: light, dark: dark)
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
    /// Ouro HX's Coral, warmed into Poopalz's browns and creams in both schemes.
    static let poopalz: OuroTheme = {
        let base = OuroTokens.theme(.coral)
        let light = base.light.poopalz(
            background: 0xFEF4E4, foreground: 0x3B2314, card: 0xFFFAF1, primary: 0x7A4726, primaryForeground: 0xFFF8EE,
            secondary: 0xF6E6CF, secondaryForeground: 0x3B2314, muted: 0xF5E7D2, mutedForeground: 0x7A5A44,
            accent: 0xF2DDBF, accentForeground: 0x3B2314, border: 0xEAD6BA, input: 0xE0C8A8, ring: 0xA0673C)
        let dark = base.dark.poopalz(
            background: 0x1E140E, foreground: 0xF7EAD7, card: 0x2A1C13, primary: 0xD9A272, primaryForeground: 0x24160D,
            secondary: 0x36251A, secondaryForeground: 0xF7EAD7, muted: 0x33241A, mutedForeground: 0xC9AE92,
            accent: 0x3F2B1E, accentForeground: 0xF7EAD7, border: 0x4A3526, input: 0x5A4230, ring: 0xD9A272)
        return OuroTheme(name: base.name, light: light, dark: dark, radius: base.radius, extras: base.extras, heading: base.heading,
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

/// The rounded, friendly type Poopalz uses for headings.
extension Font {
    static func poopalz(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, design: .rounded, weight: weight)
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
