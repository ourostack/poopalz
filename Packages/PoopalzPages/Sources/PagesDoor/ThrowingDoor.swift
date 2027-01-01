// The same as Door.swift for `App.Throwing`, which draws at every frame and so has a door of its own: JSON in, a framed
// packet out. It may be on another thread than the pages.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzPages

nonisolated(unsafe) private var throwing = Throwing()
nonisolated(unsafe) private var said = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)
nonisolated(unsafe) private var drawn = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)

#if os(WASI)
@_expose(wasm, "play_room")
#endif
@_cdecl("play_room") public func playRoom(_ count: Int32) -> UnsafeMutablePointer<UInt8> {
    said.deallocate()
    said = .allocate(capacity: max(1, Int(count)))
    return said.baseAddress!
}

#if os(WASI)
@_expose(wasm, "play_on")
#endif
@_cdecl("play_on") public func playOn(_ count: Int32) -> Int32 {
    guard let (happened, now) = try? Throwing.Happened.read(Data(said.prefix(Int(count)))), let scene = try? throwing.hear(happened, now: now).packet.framed else { return -1 }
    drawn.deallocate()
    drawn = .allocate(capacity: max(1, scene.count))
    _ = drawn.initialize(from: scene)
    return Int32(scene.count)
}

#if os(WASI)
@_expose(wasm, "play_reply")
#endif
@_cdecl("play_reply") public func playReply() -> UnsafeMutablePointer<UInt8> { drawn.baseAddress! }
