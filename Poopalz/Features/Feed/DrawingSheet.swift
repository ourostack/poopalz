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
        context.coordinator.paper = self
        canvas.tool = PKInkingTool(.monoline, color: ink, width: 16)
        // Only an undo is news to it.
        if canvas.drawing.strokes.count > drawing.strokes.count { canvas.drawing = drawing }
    }

    func makeCoordinator() -> Coordinator { Coordinator(paper: self) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var paper: Paper
        init(paper: Paper) { self.paper = paper }
        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            if canvas.drawing.strokes.count != paper.drawing.strokes.count { paper.drawing = canvas.drawing }
        }
    }
}
