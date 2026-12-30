import OuroHX
import PencilKit
import SwiftUI

/// Draw one with your finger. It's sent as it's drawn.
struct DrawingSheet: View {
    /// Kept until it has gone, so one that couldn't be sent isn't lost.
    @Binding var drawing: PKDrawing
    let onDone: (Data) -> Void
    @State private var ink = 0
    @State private var pen = Pen()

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
            Paper(drawing: $drawing, pen: pen, ink: UIColor(hex: Self.inks[ink].hex))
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
                OuroButton("Undo", systemImage: "arrow.uturn.backward", variant: .soft, shape: .pill) { pen.undo() }
                    .accessibilityIdentifier("draw.undo")
                OuroButton("Done", shape: .pill) { if let png = pen.finished().png { onDone(png) } }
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
    let pen: Pen
    let ink: UIColor

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        pen.pick(up: canvas, for: $drawing)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        canvas.tool = PKInkingTool(.monoline, color: ink, width: 16)
        pen.follow($drawing)
    }
}

/// Keeps the page the same as the paper. The paper is always right, as it can have lines the page hasn't heard of yet,
/// unless something else has changed the page, such as sending what was on it.
@MainActor final class Pen: NSObject, PKCanvasViewDelegate {
    private var canvas: PKCanvasView?
    private var page: Binding<PKDrawing>?
    /// What it last put on the page.
    private var told = PKDrawing()
    private var isFollowing = false

    func pick(up canvas: PKCanvasView, for page: Binding<PKDrawing>) {
        (self.canvas, self.page, told) = (canvas, page, page.wrappedValue)
        canvas.drawing = told
        canvas.delegate = self
    }

    func undo() {
        guard let canvas, !canvas.drawing.strokes.isEmpty else { return }
        canvas.drawing.strokes.removeLast()
        tell()
    }

    /// All that's on the paper, which the page now has too.
    func finished() -> PKDrawing {
        tell()
        return told
    }

    /// Takes what's on the page if somebody else put it there. While the screen is being drawn, a page it was given
    /// earlier still reads as it was then, so it needs the one being drawn.
    func follow(_ page: Binding<PKDrawing>) {
        self.page = page
        guard let canvas, page.wrappedValue != told else { return }
        told = page.wrappedValue
        isFollowing = true
        canvas.drawing = told
        isFollowing = false
    }

    func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
        // Not while the screen is being drawn.
        if !isFollowing { tell() }
    }

    private func tell() {
        guard let canvas, let page, canvas.drawing != told else { return }
        told = canvas.drawing
        page.wrappedValue = told
    }
}
