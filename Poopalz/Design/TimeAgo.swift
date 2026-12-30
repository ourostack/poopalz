import SwiftUI

/// "3 minutes ago", kept up to date while it's on screen. Every "ago" in the app comes from here.
struct TimeAgo<Content: View>: View {
    private let date: Date
    private let content: (String) -> Content

    init(_ date: Date, @ViewBuilder content: @escaping (String) -> Content) {
        (self.date, self.content) = (date, content)
    }

    var body: some View {
        // Counted from the moment itself, so it turns over exactly when another minute has passed.
        TimelineView(.periodic(from: date, by: 60)) { _ in content(timeAgo(date)) }
    }
}

/// The first minute is "just now": seconds would tick on every row, and be old as soon as you'd read them.
func timeAgo(_ date: Date, now: Date = .now, isBrief: Bool = false) -> String {
    // Whole minutes gone by, because the format rounds to the nearest. The clock can wake a hair short of the minute.
    let minutes = ((now.timeIntervalSince(date) + 0.5) / 60).rounded(.down)
    guard minutes >= 1 else { return "just now" }
    var style = Date.AnchoredRelativeFormatStyle(anchor: date, presentation: .named, unitsStyle: isBrief ? .narrow : .wide)
    // Britain and Australia's brief one is "59 mins ago", which isn't.
    if isBrief { style = style.locale(Locale(identifier: "en_US")) }
    return style.format(date.addingTimeInterval(minutes * 60))
}
