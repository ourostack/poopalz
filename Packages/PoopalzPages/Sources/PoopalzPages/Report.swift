#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The private log as a printable table for a doctor: a row for each drop, newest first. This breaks the lines and the pages, so
/// the report is the same whichever platform draws it.
struct Report: Equatable {
    /// One line of words on a page, in points from its top left corner.
    struct Line: Equatable {
        var text: String
        var x: Double
        /// Where the letters stand, not their top.
        var y: Double
        var size: Double = 10
        var isBold = false
        var color = Report.ink
        /// How much room there is. A font wider than the one measured here is squeezed into it.
        var width: Double
    }

    /// US Letter.
    static let size = (width: 612.0, height: 792.0)
    static let ink = "#3B2314", headInk = "#7A4726"
    private static let columns: [(title: String, x: Double)] = [("When", 40), ("Kind", 165), ("Bristol", 245), ("Form", 285), ("Noticed", 345), ("Ate", 455)]
    private static let lineHeight = 12.0
    private static let bottom = size.height - 35

    private(set) var pages: [[Line]] = []
    private var top = 40.0

    /// `when` has the device's own words for each entry's time, in the log's order, and `made` those for now.
    init(log: GutLog, name: String, when: [String], made: String) {
        pages = [[]]
        put("Poopalz gut log", x: 40, size: 22, isBold: true)
        top += 32
        put("\(name.replacing("\n", with: " ")) · \(Export.drops(log.count)) · exported \(made)", x: 40)
        top += 16
        put("Self-reported, for talking with a doctor. Not a diagnosis.", x: 40)
        top += 26
        putHead()
        for (entry, when) in zip(log.entries, when).reversed() {
            let cells = [when, entry.kindName, entry.bristol.map { "\($0.rawValue)" } ?? "", entry.form?.label ?? "", entry.noticeLabels.joined(separator: ", "), entry.ateWords]
            putRow(cells.enumerated().map { Self.wrapped($1.isEmpty ? "–" : $1, width: Self.width(of: $0)) })
        }
    }

    private static func width(of column: Int) -> Double {
        let end = column + 1 < columns.count ? columns[column + 1].x : size.width - 32
        return end - columns[column].x - 8
    }

    private mutating func put(_ text: String, x: Double, size: Double = 10, isBold: Bool = false, color: String = ink, width: Double? = nil) {
        pages[pages.count - 1].append(Line(text: text, x: x, y: top + (size * 0.95).rounded(), size: size, isBold: isBold, color: color, width: width ?? Self.size.width - 32 - x))
    }

    private mutating func putHead() {
        for (index, column) in Self.columns.enumerated() { put(column.title, x: column.x, isBold: true, color: Self.headInk, width: Self.width(of: index)) }
        top += 18
    }

    private mutating func turnPage() {
        pages.append([])
        top = 40
        putHead()
    }

    /// Keeps a row on one page, unless it's taller than a page.
    private mutating func putRow(_ cells: [[String]]) {
        let height = Double(cells.map(\.count).max() ?? 0) * Self.lineHeight
        if top + height > Self.bottom { turnPage() }
        for line in 0..<(cells.map(\.count).max() ?? 0) {
            if top + Self.lineHeight > Self.bottom { turnPage() }
            for (index, cell) in cells.enumerated() where line < cell.count { put(cell[line], x: Self.columns[index].x, width: Self.width(of: index)) }
            top += Self.lineHeight
        }
        top += 3
    }

    // MARK: Breaking lines

    /// `text` in lines no wider than `width` at 10 points. A word that is wider than a line by itself is broken.
    static func wrapped(_ text: String, width: Double) -> [String] {
        text.split(whereSeparator: \.isNewline).flatMap { paragraph in
            var lines: [String] = [], line = ""
            for word in paragraph.split(separator: " ") {
                let longer = line.isEmpty ? String(word) : line + " " + word
                if measured(longer) <= width { line = longer; continue }
                if !line.isEmpty { lines.append(line) }
                line = ""
                for letter in word {
                    if !line.isEmpty, measured(line + String(letter)) > width { lines.append(line); line = "" }
                    line.append(letter)
                }
            }
            return line.isEmpty ? lines : lines + [line]
        }
    }

    static func measured(_ text: String) -> Double { Double(text.reduce(0) { $0 + width($1) }) / 100 }

    /// In thousandths of the font's size, as Helvetica has them from the space on.
    private static let widths = [
        278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
        1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
        333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
    ]

    private static func width(_ letter: Character) -> Int {
        if let ascii = letter.asciiValue, ascii >= 32, ascii < 127 { return widths[Int(ascii) - 32] }
        // Chinese, emoji and the like are as wide as they're tall. Other letters are mostly about this wide.
        return letter.unicodeScalars.contains { $0.value >= 0x2600 } ? 1000 : 600
    }
}
