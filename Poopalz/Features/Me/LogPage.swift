import OuroHX
import PoopalzCore
import SwiftUI

/// Your private log as a list, newest first, a day to a heading. On the open Duo it is the left page of Me, beside the
/// Gut Report; on a phone, Me links to it.
struct LogPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PoopalzStack {
            LogScreen(entries: model.log.entries)
        }
    }
}

/// The log list under its own top bar: a page of its own in a book, or pushed from Me on a phone.
struct LogScreen: View {
    let entries: [GutLogEntry]
    var pushed = false
    @Environment(AppModel.self) private var model
    @OuroKeptState private var details: DetailsTarget? = nil
    @State private var deleting = DeletePooQuestion()
    @OuroKeptState private var adding: Int? = nil
    @Environment(\.ouroToast) private var toast

    var body: some View {
        LogList(entries: entries) { details = DetailsTarget(id: $0.id, visit: model.visit) } onDelete: { deleting.ask(aboutEntry: $0.id, in: model) } onAdd: { adding = model.visit }
            .detailsSheet($details, visit: model.visit)
            .deletePooDialog($deleting)
            .ouroFoldSheet(isPresented: model.sheet($adding), surface: Palette.cream, closeLabel: nil) {
                EarlierSheet(at: EarlierSheet.start(from: .now), onAdd: add)
                    .presentationDetents([.large])
                    .presentationBackground(Palette.cream)
            }
            .background(Palette.cream)
            .poopalzTopBar("Your log", pushed: pushed)
    }

    private func add(_ kind: PooType, at: Date, showPals: Bool) {
        // A second tap as it closes isn't another poo.
        guard adding != nil else { return }
        adding = nil
        model.addEarlier(kind, at: at, showing: showPals ? .all : .pals([]))
        Task {
            await model.logSaved()
            if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) } else { toast("Added to \(LogDay.title(of: at))", tone: .success) }
        }
    }
}

/// Makes a page that's pushed, and reads nothing itself: a pushed page that has an `@Environment` or an `@OuroKeptState` of
/// its own can freeze the app as it opens (#335, ouro-ui-apple#682). Ouro UI's `OuroPushedPage` replaces it once it's released.
struct PushedPage<Page: View>: View {
    @ViewBuilder var page: () -> Page

    var body: some View { page() }
}

/// One day of the log.
struct LogDay: Identifiable, Equatable {
    let day: Date
    /// Newest first.
    let entries: [GutLogEntry]
    var id: Date { day }

    /// The log's days, newest first, each with its drops newest first.
    static func days(of entries: [GutLogEntry], calendar: Calendar = .current) -> [LogDay] {
        Dictionary(grouping: entries) { calendar.startOfDay(for: $0.at) }
            .map { LogDay(day: $0.key, entries: $0.value.sorted { $0.at > $1.at }) }
            .sorted { $0.day > $1.day }
    }

    func title(asOf now: Date = .now, calendar: Calendar = .current) -> String { Self.title(of: day, asOf: now, calendar: calendar) }

    /// "Today", "Yesterday", then the weekday and date.
    static func title(of day: Date, asOf now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        var style = Date.FormatStyle.dateTime.weekday(.wide).month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if let locale = calendar.locale { style.locale = locale }
        return day.formatted(style)
    }

    /// What Me's link to the whole log says on a phone.
    static func linkTitle(count: Int) -> String {
        count == 1 ? "See your 1 drop" : "See all \(count) drops"
    }
}

struct LogList: View {
    let entries: [GutLogEntry]
    let onOpen: (GutLogEntry) -> Void
    let onDelete: (GutLogEntry) -> Void
    let onAdd: () -> Void

    var body: some View {
        let days = LogDay.days(of: entries)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                Label(days.isEmpty ? "Your log is private. Poopalz can't read it." : "Your log is private. Poopalz can't read it. Tap one to say how it went.", systemImage: "lock.fill")
                    .font(.poopalz(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .accessibilityIdentifier("log.private")
                OuroButton("Add one from earlier", systemImage: "plus", variant: .soft, size: .sm, shape: .pill, action: onAdd)
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("log.addEarlier")
                if days.isEmpty {
                    PalEmptyState(pose: .sleepy, title: "Nothing logged yet", message: "Drop your first one and your log starts here.") { EmptyView() }
                        .padding(.top, 24)
                        .padding(.horizontal, 20)
                } else {
                    ForEach(days) { day in
                        Text(day.title())
                            .font(.poopalz(.subheadline, weight: .heavy))
                            .foregroundStyle(Palette.cocoa)
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(day.entries) { entry in
                            Button { onOpen(entry) } label: { LogRow(entry: entry) }
                                .buttonStyle(.ouroPress)
                                .accessibilityAction(named: "Delete") { onDelete(entry) }
                                .accessibilityIdentifier("log.row")
                                .slideToDelete { onDelete(entry) }
                                .contextMenu {
                                    if SlideToDelete.isInMenu { Button("Delete", systemImage: "trash", role: .destructive) { onDelete(entry) } }
                                }
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .rowsSlide()
    }
}

struct LogRow: View {
    let entry: GutLogEntry

    private var details: String {
        var parts: [String] = []
        if let bristol = entry.bristol { parts.append("Bristol \(bristol.rawValue): \(bristol.summary.lowercased())") }
        parts.append(contentsOf: entry.notices.sorted { $0.rawValue < $1.rawValue }.map(\.label))
        if !entry.foods.isEmpty { parts.append(entry.foods.map(\.emoji).joined()) }
        if let note = entry.ateNote, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(entry.type.emoji)
                .font(.system(size: 26))
                .frame(width: 44, height: 44)
                .background(Palette.sand, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.type.name)
                    .font(.poopalz(.headline, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                Text(entry.at, format: .dateTime.hour().minute())
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                if !details.isEmpty {
                    Text(details)
                        .font(.poopalz(.footnote, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if entry.shown?.isEmpty == false {
                Text("🥣").font(.footnote).accessibilityLabel("Shown to your inner bowl")
            }
            if entry.dropID != nil {
                Image(systemName: "person.2.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .accessibilityLabel("Sent to pals")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .contentShape(.rect)
    }
}
