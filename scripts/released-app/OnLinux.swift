import Foundation

// Only so that the client builds on Linux. The walk backs up no log, so nothing here runs.
extension NSData {
    enum Packing { case zlib }
    func compressed(using _: Packing) throws -> NSData { self }
    func decompressed(using _: Packing) throws -> NSData { self }
}
