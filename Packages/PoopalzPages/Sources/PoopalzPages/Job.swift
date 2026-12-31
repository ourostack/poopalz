#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A message or a reply on its way between the brain and the host: JSON, and the bytes it names by their place in the list.
public struct Packet {
    public var json: Data
    public var bytes: [Data]

    public init(json: Data, bytes: [Data] = []) { (self.json, self.bytes) = (json, bytes) }
}

/// Something only the host can do. It answers each one once, by its id.
struct Job: Equatable {
    enum Work: Equatable {
        case random(count: Int)
        case post(path: String, body: Data)
    }

    var id: String
    var work: Work
}

/// How a job ended.
enum Outcome: Equatable {
    case bytes(Data)
    case response(status: Int, body: Data)
    /// The host couldn't, such as `offline` or `timed-out`.
    case failed(String)
}

extension Job {
    static let api = "https://api.poopalz.com"

    /// As the host reads it. A body goes in `bytes`, and its place goes here.
    func written(bytes: inout [Data]) -> Written {
        switch work {
        case .random(let count): return Written(id: id, kind: "random", input: .init(count: count))
        case .post(let path, let body):
            bytes.append(body)
            // Sent once: a code asked for twice is two texts, and a code or a proof can't be used twice.
            return Written(id: id, kind: "request", input: .init(url: Self.api + path, method: "POST", headers: ["content-type": "application/json"],
                                                                body: bytes.count - 1, retryable: false))
        }
    }

    struct Written: Encodable {
        struct Input: Encodable {
            var count: Int?
            var url: String?
            var method: String?
            var headers: [String: String]?
            var body: Int?
            var retryable: Bool?
        }

        var id: String
        var kind: String
        var input: Input
    }
}
