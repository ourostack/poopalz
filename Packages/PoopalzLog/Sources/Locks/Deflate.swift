#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Miniz

/// Raw DEFLATE, which Apple's Compression calls `.zlib`.
enum Deflate {
    struct Damaged: Error {}

    static func pack(_ data: Data) throws -> Data {
        // A negative window leaves out zlib's header.
        let flags = Int32(tdefl_create_comp_flags_from_zip_params(6, -15, 0))
        return try taking { data, count, size in tdefl_compress_mem_to_heap(data, count, size, flags) }(data)
    }

    static func unpack(_ data: Data) throws -> Data {
        try taking { data, count, size in tinfl_decompress_mem_to_heap(data, count, size, 0) }(data)
    }

    private static func taking(_ work: @escaping (UnsafeRawPointer?, Int, UnsafeMutablePointer<Int>) -> UnsafeMutableRawPointer?) -> (Data) throws -> Data {
        { data in
            var size = 0
            guard let made = data.withUnsafeBytes({ work($0.baseAddress, $0.count, &size) }) else { throw Damaged() }
            defer { mz_free(made) }
            return Data(bytes: made, count: size)
        }
    }
}
