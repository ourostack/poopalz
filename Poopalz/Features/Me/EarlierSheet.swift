import OuroHX
import PoopalzCore
import SwiftUI

/// "Add one from earlier": when it was, then the wheel, whose middle adds it once you've picked.
struct EarlierSheet: View {
    let onAdd: (_ kind: PooType, _ at: Date, _ showPals: Bool) -> Void
    @Environment(AppModel.self) private var model
    @OuroKeptState private var at: Date
    @OuroKeptState private var kind = PooType.goodOl
    @OuroKeptState private var isPicked = false
    @OuroKeptState private var showPals = true

    init(at: Date, onAdd: @escaping (_ kind: PooType, _ at: Date, _ showPals: Bool) -> Void) {
        self.onAdd = onAdd
        _at = OuroKeptState(wrappedValue: at)
    }

    /// An hour ago, to the last five minutes: a plain place to start from.
    static func start(from now: Date) -> Date {
        let hourAgo = now.timeIntervalSinceReferenceDate - 3600
        return Date(timeIntervalSinceReferenceDate: (hourAgo / 300).rounded(.down) * 300)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Text("Add one from earlier")
                        .font(.poopalz(.title2, weight: .heavy))
                        .foregroundStyle(Palette.cocoa)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    SheetCloseButton(id: "earlier.close")
                }
                WhenField(at: $at, id: "earlier.when").frame(maxWidth: .infinity, alignment: .leading)
                PooWheel(selection: $kind, action: "Add it", id: "earlier", isPicked: $isPicked) { onAdd(kind, at, showPals) }
                    .frame(maxWidth: 380)
                if !model.isAlone {
                    Toggle(isOn: $showPals) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show my pals").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                            Text(showPals ? "It goes in The Toilet. Nobody gets a ping." : "It stays in your private log.")
                                .font(.poopalz(.footnote, weight: .regular))
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.teal)
                    .accessibilityIdentifier("earlier.pals")
                }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// When a poo was: a day and a time, never later than now.
struct WhenField: View {
    @Binding var at: Date
    let id: String
    var note: String?

    var body: some View {
        OuroField("When was it?", description: note) {
            DatePicker("When was it?", selection: $at, in: ...Date.now)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Palette.accent)
                .frame(minHeight: 44)
                .accessibilityIdentifier(id)
        }
    }
}
