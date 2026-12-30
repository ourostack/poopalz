import OuroHX
import PoopalzCore
import SwiftUI

/// A poo whose details are up, and the page visit they were opened on.
struct DetailsTarget: Identifiable {
    let id: UUID
    let visit: Int
    /// From the line under the wheel.
    var asking = false
}

extension View {
    /// The details of one poo, over the page that opened them.
    func detailsSheet(_ target: Binding<DetailsTarget?>, visit: Int, onDismiss: @escaping () -> Void = {}) -> some View {
        ouroFoldSheet(item: Binding(get: { target.wrappedValue?.visit == visit ? target.wrappedValue : nil }, set: { target.wrappedValue = $0 }),
                      surface: Palette.cream, closeLabel: nil, onDismiss: onDismiss) { target in
            DetailsSheet(id: target.id, asking: target.asking)
                .presentationDetents(target.asking ? [.medium, .large] : [.large])
                .presentationBackground(Palette.cream)
        }
    }
}

/// How one poo went: which shape, and "Notice anything?". Every tap is saved as you make it, in your private log, and it
/// stays up until you close it.
struct DetailsSheet: View {
    let id: UUID
    let asking: Bool

    @Environment(AppModel.self) private var model
    // Not `dismiss`: on a book's page the sheet is not a presentation of its own.
    @Environment(\.ouroFoldSheetClose) private var close
    @State private var isPicking = false
    @State private var isDeletingPicture = false
    @State private var deleting = DeletePooQuestion()
    /// When it was, as you pick it. Saved a moment after you stop.
    @State private var at: Date?
    /// What you had, as you type it. Saved when you stop.
    @State private var ateNote = ""
    @FocusState private var isTyping: Bool
    /// What it had when the page opened that isn't asked any more, so it can still be taken off.
    @State private var old: (notices: [GutNotice], foods: [Food]) = ([], [])
    /// Filled in this much later, you may have eaten since.
    private var isOld: Bool { entry.map { $0.at.timeIntervalSinceNow < -7200 } ?? false }
    /// Seven in a row on a phone. They wrap when the text is large.
    @ScaledMetric(relativeTo: .headline) private var tile = 42.0

    private var entry: GutLogEntry? { model.log.entries.first { $0.id == id } }
    private var bristol: BristolType? { entry?.bristol }
    private var notices: Set<GutNotice> { entry?.notices ?? [] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.logUnsaved {
                        OuroBanner("Not saved", description: AppModel.unsavedWords, tone: .warning) { EmptyView() }
                    }
                    if !asking, let entry {
                        WhenField(at: Binding(get: { at ?? entry.at }, set: { at = $0 }), id: "details.when",
                                  note: entry.dropID != nil && !model.pals.isEmpty ? "Change it and your pals see the new time. Nobody gets a ping." : nil)
                            .task(id: at) {
                                guard at != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                                saveTime()
                            }
                    }
                    if asking, let earned = entry?.earned, !earned.isEmpty { NewBadges(badges: earned) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tile), spacing: 4)], spacing: 8) {
                        ForEach(BristolType.allCases) { shape($0) }
                    }
                    Text(bristol.map { "Type \($0.rawValue): \($0.summary.lowercased())" } ?? "1 is hard, 4 is smooth, 7 is watery. Tap the closest.")
                        .font(.poopalz(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.cocoa)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Notice anything?")
                            .font(.poopalz(.title3))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                        FlowRow(GutNotice.asked + old.notices) { notice in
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
                    VStack(alignment: .leading, spacing: 10) {
                        Text(isOld ? "What'd you have the day before?" : "What've you had since yesterday?")
                            .font(.poopalz(.title3))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: tile + 14), spacing: 6)], spacing: 6) {
                            ForEach(Food.asked + old.foods) { food($0) }
                        }
                        OuroTextField("What you had", text: $ateNote, placeholder: "Or type it. Pals never get this") { isTyping = false }
                            .focused($isTyping)
                            .onChange(of: isTyping) { if !isTyping { saveNote() } }
                            .onChange(of: ateNote) { if ateNote.count > 200 { ateNote = String(ateNote.prefix(200)) } }
                            .accessibilityIdentifier("ate.note")
                    }
                    PrivatePictureRow(entry: id, isDeleting: $isDeletingPicture)
                    if let entry, entry.dropID != nil, !model.pals.isEmpty { InnerBowlRow(entry: entry, isPicking: $isPicking) }
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Your log is private. Poopalz can't read it.", systemImage: "lock.fill")
                            .font(.poopalz(.footnote, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                        SourceLink(source: .bristol)
                    }
                    OuroButton("Delete this poo", systemImage: "trash", tone: .destructive, variant: .plain, size: .sm) { deleting.ask(aboutEntry: id, in: model) }
                        .accessibilityIdentifier("details.delete")
                }
                .padding(20)
                .animation(.smooth, value: notices)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                ateNote = entry?.ateNote ?? ""
                old = (GutNotice.allCases.filter { notices.contains($0) && !GutNotice.asked.contains($0) }, (entry?.foods ?? []).filter { !Food.asked.contains($0) })
            }
            .onDisappear {
                saveNote()
                saveTime()
            }
            .navigationDestination(isPresented: $isPicking) {
                if let entry { PushedPage { InnerBowlPicker(entry: entry, isUp: $isPicking) } }
            }
            .background(Palette.cream)
            .navigationTitle(asking ? "How'd it go?" : entry.map { "\($0.type.emoji) \($0.at.formatted(date: .omitted, time: .shortened))" } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        saveNote()
                        saveTime()
                        close()
                    }
                        .accessibilityIdentifier("details.done")
                }
            }
        }
        .ouroConfirmDialog("Delete this picture?", isPresented: $isDeletingPicture, description: "Poopalz can't get it back.",
                           confirmLabel: "Delete picture", tone: .destructive) { model.privatePictures.delete([id]) }
        .deletePooDialog($deleting) { close() }
        // Deleted from The Toilet beside it on an open Duo, or on another phone.
        .onChange(of: entry == nil) { _, isGone in if isGone { close() } }
    }

    private var sources: [HealthSource] {
        var seen: Set<HealthSource> = []
        return GutNotice.allCases.filter { notices.contains($0) && $0.isRedFlag }.map { RedFlag.noticed($0).source }.filter { seen.insert($0).inserted }
    }

    private func shape(_ type: BristolType) -> some View {
        let selected = bristol == type
        return Button {
            model.addDetails(to: id, bristol: selected ? nil : type, notices: notices)
        } label: {
            VStack(spacing: 4) {
                BristolShape(type: type).frame(height: 32)
                Text("\(type.rawValue)").font(.poopalz(.headline, weight: .heavy)).foregroundStyle(Palette.cocoa)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .background(selected ? Palette.caramel.opacity(0.28) : Palette.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Palette.accent : Palette.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel("Type \(type.rawValue): \(type.summary)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("bristol.\(type.rawValue)")
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func food(_ food: Food) -> some View {
        let on = entry?.foods.contains(food) == true
        return Button {
            model.changeDetails(of: id) { $0.ate = ($0.ate ?? []).symmetricDifference([food.rawValue]) }
        } label: {
            VStack(spacing: 1) {
                Text(food.emoji).font(.system(size: 22))
                Text(food.label).font(.poopalz(.caption, weight: .semibold)).foregroundStyle(Palette.cocoa).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(on ? Palette.caramel.opacity(0.28) : Palette.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Palette.accent : Palette.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel(food.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("ate.\(food.rawValue)")
        .sensoryFeedback(.selection, trigger: on)
    }

    private func saveNote() {
        let words = ateNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let entry, words != entry.ateNote ?? "" else { return }
        model.changeDetails(of: id) { $0.ateNote = words }
    }

    private func saveTime() {
        guard let at else { return }
        self.at = nil
        model.changeTime(of: id, to: at)
    }

    private func noticeChip(_ notice: GutNotice) -> some View {
        let on = notices.contains(notice)
        return Button {
            model.addDetails(to: id, bristol: bristol, notices: notices.symmetricDifference([notice]))
        } label: {
            Text(notice.label)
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

    /// Its natural size, or as tall as it needs when that's wider than a whole row.
    private func size(of subview: LayoutSubview, in width: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        return size.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : size
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = size(of: subview, in: width)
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
            let size = size(of: subview, in: bounds.width)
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
