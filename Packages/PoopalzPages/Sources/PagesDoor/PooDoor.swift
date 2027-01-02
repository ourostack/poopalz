// The same as Door.swift for the poo in the middle of `App.Wheel`, who's drawn at every frame and so has a door of his own: JSON
// in, a framed packet out. It may be on another thread than the pages.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzPages

nonisolated(unsafe) private var stage = PooStage()
nonisolated(unsafe) private var told = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)
nonisolated(unsafe) private var shown = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)

#if os(WASI)
@_expose(wasm, "poo_room")
#endif
@_cdecl("poo_room") public func pooRoom(_ count: Int32) -> UnsafeMutablePointer<UInt8> {
    told.deallocate()
    told = .allocate(capacity: max(1, Int(count)))
    return told.baseAddress!
}

#if os(WASI)
@_expose(wasm, "poo_on")
#endif
@_cdecl("poo_on") public func pooOn(_ count: Int32) -> Int32 {
    guard let reply = try? stage.reply(to: Data(told.prefix(Int(count)))).framed else { return -1 }
    shown.deallocate()
    shown = .allocate(capacity: max(1, reply.count))
    _ = shown.initialize(from: reply)
    return Int32(reply.count)
}

#if os(WASI)
@_expose(wasm, "poo_reply")
#endif
@_cdecl("poo_reply") public func pooReply() -> UnsafeMutablePointer<UInt8> { shown.baseAddress! }
