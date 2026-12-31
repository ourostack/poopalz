import Foundation

// Only so that the client builds on Linux. The walk backs up no log and shows no review, so nothing here runs.
extension NSData {
    enum Packing { case zlib }
    func compressed(using _: Packing) throws -> NSData { self }
    func decompressed(using _: Packing) throws -> NSData { self }
}

struct WeightWords {
    enum Width { case wide, abbreviated, narrow }
    enum Usage { case general, asProvided, personWeight }
    static func measurement(width _: Width, usage _: Usage, numberFormatStyle _: FloatingPointFormatStyle<Double>) -> WeightWords { WeightWords() }
}

extension Measurement where UnitType == UnitMass {
    func formatted(_: WeightWords) -> String { description }
}
