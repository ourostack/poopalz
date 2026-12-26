import OuroHX
import PoopalzCore
import SwiftUI
import UIKit

/// Makes the PDF and CSV on the phone, then hands them to the share sheet. Nothing is uploaded.
struct ExportSheet: View {
    let log: GutLog
    let name: String
    @State private var files: (pdf: URL, csv: URL)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("For your doctor")
                .font(.poopalz(.title2, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .padding(.top, 28)
            Text("\(log.count) drops, with any Bristol types and things you noticed. Made on this phone; you choose where it goes.")
                .font(.poopalz(.body, weight: .regular))
                .foregroundStyle(Palette.muted)
            if let files {
                ShareLink(item: files.pdf) {
                    Label("Share PDF", systemImage: "doc.richtext.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.ouro(.solid, shape: .pill, fullWidth: true))
                ShareLink(item: files.csv) {
                    Label("Share spreadsheet (CSV)", systemImage: "tablecells").frame(maxWidth: .infinity)
                }
                .buttonStyle(.ouro(.soft, shape: .pill, fullWidth: true))
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .task { files = try? LogDocuments.write(log: log, name: name) }
    }
}

enum LogDocuments {
    private static var dir: URL { FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true) }

    /// Deletes the last export, which holds the whole log. iOS might keep it for days.
    static func forget() { try? FileManager.default.removeItem(at: dir) }

    static func write(log: GutLog, name: String) throws -> (pdf: URL, csv: URL) {
        forget()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let csv = dir.appendingPathComponent("Poopalz gut log.csv")
        try LogExport.csv(log).write(to: csv, atomically: true, encoding: .utf8)
        let pdf = dir.appendingPathComponent("Poopalz gut log.pdf")
        try pdfData(log: log, name: name).write(to: pdf, options: .atomic)
        return (pdf, csv)
    }

    /// A plain, printable table: one row per drop, newest first.
    static func pdfData(log: GutLog, name: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let date = DateFormatter()
        date.dateStyle = .medium
        date.timeStyle = .short
        let title: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor(hex: 0x3B2314)]
        let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor(hex: 0x3B2314)]
        let head: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: UIColor(hex: 0x7A4726)]
        let columns: [CGFloat] = [40, 165, 245, 285, 345, 455]
        let rows = log.entries.reversed()
        return renderer.pdfData { context in
            var y: CGFloat = 0
            func newPage(first: Bool) {
                context.beginPage()
                y = 40
                if first {
                    "Poopalz gut log".draw(at: CGPoint(x: 40, y: y), withAttributes: title)
                    y += 32
                    "\(name) · \(log.count) drops · exported \(date.string(from: Date()))".draw(at: CGPoint(x: 40, y: y), withAttributes: body)
                    y += 16
                    "Self-reported, for talking with a doctor. Not a diagnosis.".draw(at: CGPoint(x: 40, y: y), withAttributes: body)
                    y += 26
                }
                for (text, x) in zip(["When", "Kind", "Bristol", "Form", "Noticed", "Ate"], columns) {
                    text.draw(at: CGPoint(x: x, y: y), withAttributes: head)
                }
                y += 18
            }
            newPage(first: true)
            for entry in rows {
                let noticed = GutNotice.allCases.filter { entry.notices.contains($0) }.map(\.label).joined(separator: ", ")
                let cells = [date.string(from: entry.at), entry.type.name, entry.bristol.map { "\($0.rawValue)" } ?? "–",
                             entry.form?.label ?? "–", noticed.isEmpty ? "–" : noticed, entry.ateWords.isEmpty ? "–" : entry.ateWords]
                // As tall as its longest cell. Both of the last two can run on.
                let widths = zip(columns, columns.dropFirst() + [page.width - 32]).map { $1 - $0 - 8 }
                let height = zip(cells, widths).map { $0.boundingRect(with: CGSize(width: $1, height: 400), options: .usesLineFragmentOrigin, attributes: body, context: nil).height.rounded(.up) }.max() ?? 0
                if y + height > page.height - 35 { newPage(first: false) }
                for (index, text) in cells.enumerated() { text.draw(with: CGRect(x: columns[index], y: y, width: widths[index], height: height), options: .usesLineFragmentOrigin, attributes: body, context: nil) }
                y += height + 3
            }
        }
    }
}
