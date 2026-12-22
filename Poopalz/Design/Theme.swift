import OuroHX
import SwiftUI
import UIKit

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
