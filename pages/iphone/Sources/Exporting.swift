import OuroApp
import UIKit

/// Makes the files the Export page asks for, and hands them to the share sheet. What it can ask, and what comes back, is at the top
/// of `Export.swift`.
@MainActor enum Exporting {
    static func add(to jobs: inout OuroAppJobs) {
        jobs.kind("App.Export") { try await answer($0) }
    }

    private static func answer(_ input: OuroAppValue) async throws -> OuroAppValue {
        switch input["do"]?.string {
        case "times": return times((input["at"]?.array ?? []).compactMap(\.number))
        case "csv": try share(Data((input["text"]?.string ?? "").utf8), as: input["name"]?.string)
        case "pdf": try share(pdf(input), as: input["name"]?.string)
        default: throw OuroAppFailure.unsupported
        }
        return .null
    }

    private static func times(_ all: [Double]) -> OuroAppValue {
        let words = DateFormatter()
        (words.dateStyle, words.timeStyle) = (.medium, .short)
        let dates = all.map { Date(timeIntervalSince1970: $0 / 1000) }
        return .object(["minutes": .array(dates.map { .number(Double(TimeZone.current.secondsFromGMT(for: $0)) / 60) }), "words": .array(dates.map { .string(words.string(from: $0)) })])
    }

    private static func pdf(_ input: OuroAppValue) -> Data {
        let page = CGRect(x: 0, y: 0, width: input["width"]?.number ?? 612, height: input["height"]?.number ?? 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            for lines in input["pages"]?.array ?? [] {
                pdf.beginPage()
                for line in lines.array ?? [] { draw(line, in: pdf.cgContext) }
            }
        }
    }

    private static func draw(_ line: OuroAppValue, in context: CGContext) {
        let size = line["size"]?.number ?? 10, room = line["width"]?.number ?? 0
        let font = UIFont(name: line["bold"]?.bool == true ? "Helvetica-Bold" : "Helvetica", size: size) ?? .systemFont(ofSize: size)
        let hex = Int(line["color"]?.string?.dropFirst() ?? "", radix: 16) ?? 0
        let color = UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        let text = NSAttributedString(string: line["text"]?.string ?? "", attributes: [.font: font, .foregroundColor: color])
        context.saveGState()
        context.translateBy(x: line["x"]?.number ?? 0, y: line["y"]?.number ?? 0)
        context.scaleBy(x: min(1, room / max(1, text.size().width)), y: 1)
        // At the letters' feet, even for a line in a taller font, such as an emoji's.
        text.draw(with: .zero, options: [], context: nil)
        context.restoreGState()
    }

    // MARK: Sharing

    private nonisolated static var folder: URL { .temporaryDirectory.appending(path: "export") }

    /// Deletes the last export, which holds the whole log. iOS might keep it for days.
    nonisolated static func forget() { try? FileManager.default.removeItem(at: folder) }

    private static func share(_ data: Data, as name: String?) throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let name, var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController else { throw OuroAppFailure.refused }
        while let over = top.presentedViewController, !over.isBeingDismissed { top = over }
        forget()
        let file = folder.appending(path: name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            forget()
            throw OuroAppFailure.refused
        }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // Gone at once when they close the sheet. What they picked may still read it, so otherwise it goes before the next one, or
        // when the app next opens.
        sheet.completionWithItemsHandler = { picked, _, _, _ in if picked == nil { forget() } }
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        top.present(sheet, animated: true)
    }
}
