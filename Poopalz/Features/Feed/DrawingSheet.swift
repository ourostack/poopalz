import OuroHX
import PencilKit
import SwiftUI

/// Draw one with your finger. It's sent as it's drawn.
struct DrawingSheet: View {
    /// Kept until it has gone, so one that couldn't be sent isn't lost.
    @Binding var drawing: PKDrawing
    let onDone: (Data) -> Void
    @State private var ink = 0

    private static let inks: [(name: String, hex: UInt32)] = [
        ("Brown", 0x71421D), ("Black", 0x1E140E), ("White", 0xFFFFFF), ("Red", 0xE0483B), ("Yellow", 0xF5C33B), ("Green", 0x4EAC63), ("Blue", 0x4A90D9),
    ]

    var body: some View {
        VStack(spacing: 14) {
            Text("Draw your own")
                .font(.poopalz(.title2, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                // Bigger than this takes the paper's room.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("draw.title")
                // Room for Close, and as much on the other side so it stays in the middle.
                .padding(.horizontal, 44)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    SheetCloseButton(id: "draw.close")
                }
            Paper(drawing: $drawing, ink: UIColor(hex: Self.inks[ink].hex))
                .aspectRatio(1, contentMode: .fit)
                .background(Color(hex: 0xE7E0D5))
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel("Paper")
                .accessibilityValue(drawing.strokes.count == 1 ? "1 line" : "\(drawing.strokes.count) lines")
                .accessibilityAddTraits(.allowsDirectInteraction)
                .accessibilityIdentifier("draw.paper")
            HStack(spacing: 0) {
                ForEach(Self.inks.indices, id: \.self) { index in
                    Button { ink = index } label: {
                        Circle()
                            .fill(Color(hex: Self.inks[index].hex))
                            .overlay(Circle().strokeBorder(Palette.line))
                            .padding(ink == index ? 2 : 7)
                            .overlay { if ink == index { Circle().strokeBorder(Palette.accent, lineWidth: 2).padding(-1) } }
                            .frame(width: 36, height: 36)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityLabel(Self.inks[index].name)
                    .accessibilityAddTraits(ink == index ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                OuroButton("Undo", systemImage: "arrow.uturn.backward", variant: .soft, shape: .pill) { drawing.strokes.removeLast() }
                    .accessibilityIdentifier("draw.undo")
                OuroButton("Done", shape: .pill) { if let png = drawing.png { onDone(png) } }
                    .accessibilityIdentifier("draw.done")
            }
            // Any bigger and the words break in the middle.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .disabled(drawing.strokes.isEmpty)
        }
        .padding(20)
        .frame(maxWidth: 480)
        // A finger drawing down the page isn't one putting it away.
        .interactiveDismissDisabled(!drawing.strokes.isEmpty)
    }
}

@MainActor private extension PKDrawing {
    /// Only what was drawn, with nothing behind it.
    var png: Data? {
        guard !bounds.isEmpty else { return nil }
        var image: UIImage?
        // In the dark PencilKit turns its colours inside out.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { image = self.image(from: bounds, scale: max(1, Pictures.width / max(bounds.width, bounds.height))) }
        return image.flatMap(Pictures.small)
    }
}

private struct Paper: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    let ink: UIColor

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.drawing = $drawing
        canvas.tool = PKInkingTool(.monoline, color: ink, width: 16)
        context.coordinator.undo(on: canvas)
    }

    func makeCoordinator() -> Pen { Pen($drawing) }
}

/// Keeps the paper and what's on it the same.
@MainActor final class Pen: NSObject, PKCanvasViewDelegate {
    var drawing: Binding<PKDrawing>
    /// How many lines it last told us of. The paper can have more, just drawn, and those aren't undone.
    private var told: Int
    private var isUndoing = false

    init(_ drawing: Binding<PKDrawing>) { (self.drawing, told) = (drawing, drawing.wrappedValue.strokes.count) }

    /// Takes off as many lines as have been undone since.
    func undo(on canvas: PKCanvasView) {
        let undone = told - drawing.wrappedValue.strokes.count
        guard undone > 0 else { return }
        told -= undone
        isUndoing = true
        canvas.drawing.strokes.removeLast(min(undone, canvas.drawing.strokes.count))
        isUndoing = false
        // Not while the screen is being drawn.
        Task { tell(canvas) }
    }

    func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
        if !isUndoing, canvas.drawing.strokes.count > told { tell(canvas) }
    }

    private func tell(_ canvas: PKCanvasView) {
        told = canvas.drawing.strokes.count
        if drawing.wrappedValue.strokes.count != told { drawing.wrappedValue = canvas.drawing }
    }
}
