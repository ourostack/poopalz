import OuroHX
import PoopalzCore
import SwiftUI

/// The optional private step after a drop: the Bristol type and "Notice anything?". Yours only.
struct DetailsSheet: View {
    let onSave: (BristolType?, Set<GutNotice>) -> Void

    @OuroKeptState private var bristol: BristolType? = nil
    @OuroKeptState private var notices: Set<GutNotice> = []
    // Not `dismiss`: on a book's page the sheet is not a presentation of its own.
    @Environment(\.ouroFoldSheetClose) private var close

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Label("Private: your pals never see it, and Poopalz can't read it.", systemImage: "lock.fill")
                        .font(.poopalz(.footnote, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.caramel.opacity(0.18), in: .rect(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Which looks most like it?")
                            .font(.poopalz(.title3))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                        Text("The Bristol scale, 1 (hard) to 7 (watery). Pick one, or skip it.")
                            .font(.poopalz(.subheadline, weight: .regular))
                            .foregroundStyle(Palette.muted)
                        SourceLink(source: .bristol)
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(BristolType.allCases) { type in
                                bristolTile(type)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Notice anything?")
                            .font(.poopalz(.title3))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                        FlowRow(GutNotice.allCases) { notice in
                            noticeChip(notice)
                        }
                        if notices.contains(where: \.isRedFlag) {
                            Text("Thanks for noting it. Usually it's nothing serious, but it's worth getting checked. Your Me tab has more.")
                                .font(.poopalz(.footnote, weight: .regular))
                                .foregroundStyle(Palette.muted)
                                .transition(.opacity)
                            ForEach(sources, id: \.self) { SourceLink(source: $0) }
                        }
                    }
                }
                .padding(20)
                .animation(.smooth, value: notices)
            }
            .background(Palette.cream)
            .navigationTitle("Private details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { close() }
                        .accessibilityIdentifier("details.skip")
                }
            }
            .safeAreaInset(edge: .bottom) {
                OuroButton("Save privately", systemImage: "lock.fill", size: .lg, shape: .pill, fullWidth: true, haptic: .finished) {
                    onSave(bristol, notices)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Palette.cream)
                .accessibilityIdentifier("details.save")
            }
        }
    }

    private var sources: [HealthSource] {
        var seen: Set<HealthSource> = []
        return GutNotice.allCases.filter { notices.contains($0) && $0.isRedFlag }.map { RedFlag.noticed($0).source }.filter { seen.insert($0).inserted }
    }

    private func bristolTile(_ type: BristolType) -> some View {
        let selected = bristol == type
        return Button {
            bristol = selected ? nil : type
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Type \(type.rawValue)").font(.poopalz(.caption, weight: .heavy)).foregroundStyle(Palette.accent)
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent) }
                }
                BristolShape(type: type)
                    .frame(height: 44)
                Text(type.summary)
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.cocoa)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(selected ? Palette.caramel.opacity(0.28) : Palette.card, in: .rect(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(selected ? Palette.accent : Palette.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel("Type \(type.rawValue): \(type.summary)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("bristol.\(type.rawValue)")
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func noticeChip(_ notice: GutNotice) -> some View {
        let on = notices.contains(notice)
        return Button {
            if on { notices.remove(notice) } else { notices.insert(notice) }
        } label: {
            Label(notice.label, systemImage: on ? "checkmark" : "plus")
                .font(.poopalz(.subheadline, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .foregroundStyle(on ? Palette.cream : Palette.cocoa)
                .background(on ? Palette.accent : Palette.card, in: .capsule)
                .overlay(Capsule().strokeBorder(on ? .clear : Palette.line))
        }
        .buttonStyle(.ouroPress)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("notice.\(notice.rawValue)")
    }
}

/// Lays chips out in rows that wrap.
struct FlowRow<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    init(_ items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items) { content($0) }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            row = max(row, size.height)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
