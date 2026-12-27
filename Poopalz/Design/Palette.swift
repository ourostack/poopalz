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

    /// His wheel: his own colours from 2019 (🍕 took its own with it), and one between its neighbours for each of 🧱 and 🌊. One for each of `PooType.onTheWheel`
    /// (`WHEEL` in brand/original/tools/build.mjs).
    static let wheel: [UInt32] = [
        0x9C9A1E, 0x8E9D25, 0x889F2A, 0x81A02F, 0x73A33D, 0x66A64C, 0x54A260,
        0x598F53, 0x5E7B47, 0x617241, 0x64683A, 0x69562D, 0x704221,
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
