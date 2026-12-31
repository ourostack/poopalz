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

    /// One run of bytes, for a door that carries only that: the JSON and then each byte string, every one after its length
    /// as four bytes, the smallest first. `sites/app/src/packet.ts` and `Pages.kt` write and read the same.
    public init?(framed: Data) {
        var parts: [Data] = []
        var rest = framed[...]
        while !rest.isEmpty {
            guard rest.count >= 4 else { return nil }
            let length = rest.prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            rest = rest.dropFirst(4)
            guard length <= rest.count else { return nil }
            parts.append(Data(rest.prefix(Int(length))))
            rest = rest.dropFirst(Int(length))
        }
        guard let json = parts.first else { return nil }
        self.init(json: json, bytes: Array(parts.dropFirst()))
    }

    public var framed: Data {
        ([json] + bytes).reduce(into: Data()) { all, part in
            withUnsafeBytes(of: UInt32(part.count).littleEndian) { all.append(contentsOf: $0) }
            all.append(part)
        }
    }
}

/// Something only the host can do. It answers each one once, by its id.
struct Job: Equatable {
    enum Work: Equatable {
        case random(count: Int)
        case post(path: String, body: Data)
        /// Any other job in core's list, such as a save, as that list has it. Its bytes are named by their place in `bytes`.
        case ask(kind: String, input: Value, bytes: [Data] = [])
    }

    var id: String
    var work: Work
}

/// How a job ended.
enum Outcome: Equatable {
    case bytes(Data)
    case response(status: Int, body: Data)
    /// What an `ask` came to, as core's list has it, and the bytes it names.
    case value(Value, bytes: [Data])
    /// The host couldn't, such as `offline` or `timed-out`.
    case failed(String)
}

extension Job {
    static let api = "https://api.poopalz.com"

    /// The field of a job's input that names its bytes by their place, for the kinds that have one.
    private static let byteFields = ["request": "body", "file-write": "bytes", "key-write": "bytes"]

    /// As the host reads it. Its bytes go in `bytes` after those of the reply's other jobs, and their place goes here.
    func written(bytes: inout [Data]) -> Written {
        switch work {
        case .ask(let kind, let input, let given):
            var input = input
            if !bytes.isEmpty, case .fields(var fields) = input, let field = Self.byteFields[kind], let place = fields[field]?.number {
                fields[field] = .number(place + Double(bytes.count))
                input = .fields(fields)
            }
            bytes += given
            return Written(id: id, kind: kind, input: input)
        case .random(let count): return Written(id: id, kind: "random", input: .fields(["count": .number(Double(count))]))
        case .post(let path, let body):
            bytes.append(body)
            // Sent once: a code asked for twice is two texts, and a code or a proof can't be used twice.
            return Written(id: id, kind: "request", input: .fields(["url": .text(Self.api + path), "method": "POST", "headers": .fields(["content-type": "application/json"]),
                                                                  "body": .number(Double(bytes.count - 1)), "retryable": .flag(false)]))
        }
    }

    struct Written: Encodable {
        var id: String
        var kind: String
        var input: Value
    }
}
