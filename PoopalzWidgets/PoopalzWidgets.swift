import PoopalzCore
import SwiftUI
import WidgetKit

@main
struct PoopalzWidgetBundle: WidgetBundle {
    var body: some Widget {
        DropWidget()
        DropControl()
    }
}

/// One tap from the home or lock screen to the wheel. It shows nothing about you, so it's fine on a locked phone.
struct DropWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "drop", provider: Still()) { _ in DropWidgetView() }
            .configurationDisplayName("Drop One")
            .description("Straight to the wheel when nature calls.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

/// In Control Centre, on the lock screen, or on the Action button.
struct DropControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "drop.control") {
            ControlWidgetButton(action: OpenWheelIntent()) { Label("Drop One", systemImage: "toilet.fill") }
        }
        .displayName("Drop One")
        .description("Opens Poopalz on the wheel.")
    }
}

/// The widget never changes, so it has one entry and no schedule.
struct Still: TimelineProvider {
    struct Entry: TimelineEntry { let date = Date.now }

    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries: [Entry()], policy: .never)) }
}

struct DropWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    private let kinds: [PooType] = [.goodOl, .perfect, .coffee, .gassy]

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "toilet.fill").font(.title2)
                }
                .accessibilityElement()
                .accessibilityLabel("Drop one")
            case .systemMedium:
                HStack(spacing: 14) {
                    pal
                    LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 8) {
                        ForEach(kinds) { kind in
                            Link(destination: QuickDrop.url(kind)) {
                                emoji(kind)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .background(mode == .fullColor ? Palette.sand : .white.opacity(0.2), in: .rect(cornerRadius: 18, style: .continuous))
                            }
                            .accessibilityLabel("Pick \(kind.hashtag)")
                        }
                    }
                }
            default:
                pal
            }
        }
        .widgetURL(QuickDrop.url())
        .containerBackground(Palette.cream, for: .widget)
    }

    /// A tinted or clear home screen keeps only how see-through a colour is, so a solid button and its emoji both turn
    /// plain white. Only an image can ask to keep its colours, so there the emoji is drawn into one.
    @ViewBuilder private func emoji(_ kind: PooType) -> some View {
        let text = Text(kind.emoji).font(.system(size: 28))
        if mode == .fullColor {
            text
        } else if let drawn = drawing(of: text) {
            Image(uiImage: drawn).widgetAccentedRenderingMode(.fullColor)
        }
    }

    private func drawing(of text: Text) -> UIImage? {
        let renderer = ImageRenderer(content: text)
        renderer.scale = 3
        return renderer.uiImage
    }

    private var pal: some View {
        VStack(spacing: 6) {
            Image("PoseWave")
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFit()
                .accessibilityHidden(true)
            Text("Drop one")
                .font(.poopalz(.headline, weight: .heavy))
                .foregroundStyle(Palette.accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
