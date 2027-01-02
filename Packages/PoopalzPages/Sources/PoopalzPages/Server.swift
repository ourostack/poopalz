#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// What the server said no with.
struct Refusal: Decodable { var code: String; var message: String }
private struct Refused: Decodable { var error: Refusal }

extension Job.Work {
    /// Asks our server, once, as whoever the token is for.
    static func request(_ method: String, _ path: String, token: String? = nil, body: Data? = nil) -> Job.Work {
        // Without this, our server calls a kind newer than the first builds a good ol' one.
        var headers: [String: Value] = ["x-poopalz-kinds": "any"], input: [String: Value] = ["url": .text(Job.api + path), "method": .text(method), "retryable": .flag(false)]
        if let token { headers["authorization"] = .text("Bearer \(token)") }
        if body != nil {
            headers["content-type"] = "application/json"
            input["body"] = .number(0)
        }
        input["headers"] = .fields(headers)
        return .ask(kind: "request", input: .fields(input), bytes: body.map { [$0] } ?? [])
    }
}

extension Outcome {
    static let odd = "Poopalz sent something odd back. Try again in a moment."

    /// The server's answer, however it was asked. Nothing when none came.
    private var reply: (status: Int, body: Data)? {
        switch self {
        case .response(let status, let body): return (status, body)
        case .value(let value, let bytes):
            guard let status = value["status"]?.number else { return nil }
            let place = value["body"]?.number.flatMap { Int(exactly: $0) } ?? -1
            return (Int(status), bytes.indices.contains(place) ? bytes[place] : Data())
        case .bytes, .failed: return nil
        }
    }

    /// Our server said something, whatever it was.
    var hasReply: Bool { reply != nil }

    func read<Answer: Decodable>(_ type: Answer.Type, by decoder: JSONDecoder = JSONDecoder()) -> Answer? {
        guard let reply, 200..<300 ~= reply.status else { return nil }
        return try? decoder.decode(type, from: reply.body)
    }

    var isDone: Bool { reply.map { 200..<300 ~= $0.status } ?? false }

    /// Our server doesn't know whose token that was: they signed out elsewhere, or the account is gone. Only for what was asked
    /// with one, because it also says this of a wrong code.
    var isSignedOut: Bool { reply?.status == 401 }

    var refusal: Refusal? { reply.flatMap { try? JSONDecoder().decode(Refused.self, from: $0.body) }?.error }

    /// Whether asking the same again may go better, because nobody said no for good.
    var mayPass: Bool {
        guard let status = reply?.status else { return true }
        return status < 400 || status >= 500 || [401, 408, 429].contains(status)
    }

    /// What went wrong, for a person.
    var trouble: String { refusal?.message ?? (reply == nil ? "Can't reach Poopalz right now. Try again in a moment." : Self.odd) }
}
