// Writes the list of pages that Pages.swift opens: PageList <the list> <each Swift file>
import Foundation

let paths = CommandLine.arguments.dropFirst()
let pages = try paths.dropFirst().flatMap { path in
    try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline).compactMap { line in
        line.firstMatch(of: /^struct (\w+):.*\bPage\b/).map { String($0.1) }
    }
}
let list = """
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension Pages {
    static let all: [String: @Sendable (Value, Date) -> any Page] = [
\(pages.sorted().map { "        \($0).link: \($0).init(given:now:)," }.joined(separator: "\n"))
    ]
}

"""
try list.write(toFile: paths.first!, atomically: true, encoding: .utf8)
