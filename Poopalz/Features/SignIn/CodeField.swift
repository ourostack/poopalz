import AccountKit
import OuroHX
import SwiftUI

/// The six digits from a text or an email. iOS offers them above the keyboard as they arrive, and the last one sends
/// them. Drawn with Ouro HX's field colours: `OuroTextField` has no one-time-code type yet.
struct CodeField: View {
    @Binding var code: String
    var focused: FocusState<Bool>.Binding
    let complete: (String) -> Void

    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = OuroTextFieldPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroTextFieldMetrics.radius), style: .continuous)
        TextField("Six-digit code", text: $code, prompt: Text("000000").foregroundStyle(Color(palette.placeholder).opacity(0.35)))
            .textFieldStyle(.plain)
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
            .font(.system(.title, design: .rounded, weight: .semibold).monospacedDigit())
            .kerning(6)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(palette.text))
            .focused(focused)
            .padding(.horizontal, OuroTextFieldMetrics.horizontalPadding)
            .frame(maxWidth: .infinity, minHeight: OuroTextFieldMetrics.minimumHeight(.lg))
            .background { shape.fill(Color(palette.surface)) }
            .overlay {
                shape.strokeBorder(Color(focused.wrappedValue ? palette.focus : palette.edge),
                                   lineWidth: OuroTextFieldMetrics.edgeWidth * (focused.wrappedValue ? 2 : 1))
            }
            .contentShape(shape)
            .onTapGesture { focused.wrappedValue = true }
            .onChange(of: code) { _, typed in
                let digits = AccountCode.clean(typed)
                if digits != typed { code = digits } else if digits.count == AccountCode.length { complete(digits) }
            }
            .accessibilityLabel("Six-digit code")
            .accessibilityIdentifier("signin.code")
    }
}
