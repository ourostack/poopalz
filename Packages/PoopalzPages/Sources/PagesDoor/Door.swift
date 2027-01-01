// The way in from Java and the browser: ask for room, write the framed packet there, call pages_on with its length, then
// read a framed packet of that many bytes from pages_reply. One thread at a time. -1 means the message couldn't be read.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzPages

nonisolated(unsafe) private var brain = Brain()
nonisolated(unsafe) private var room = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)
nonisolated(unsafe) private var answer = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 1)

#if os(WASI)
@_expose(wasm, "pages_room")
#endif
@_cdecl("pages_room") public func pagesRoom(_ count: Int32) -> UnsafeMutablePointer<UInt8> {
    room.deallocate()
    room = .allocate(capacity: max(1, Int(count)))
    return room.baseAddress!
}

#if os(WASI)
@_expose(wasm, "pages_on")
#endif
@_cdecl("pages_on") public func pagesOn(_ count: Int32) -> Int32 {
    guard let message = Packet(framed: Data(room.prefix(Int(count)))), let reply = try? brain.reply(to: message).framed else { return -1 }
    answer.deallocate()
    answer = .allocate(capacity: max(1, reply.count))
    _ = answer.initialize(from: reply)
    return Int32(reply.count)
}

#if os(WASI)
@_expose(wasm, "pages_reply")
#endif
@_cdecl("pages_reply") public func pagesReply() -> UnsafeMutablePointer<UInt8> { answer.baseAddress! }

// The same for the poo in the middle of `App.Wheel`, who's drawn at every frame and so has a door of his own: JSON in, a
// framed packet out. It may be on another thread than the pages.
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

// The same for `App.Throwing`, which draws at every frame and so has a door of its own: JSON in, a framed packet out. It may
// be on another thread than the pages.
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
