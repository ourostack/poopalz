import Foundation
import PagesDoor
import Testing
@testable import PoopalzPages

@Suite struct DoorTests {
    @Test func aPacketIsTheSameOnTheOtherSide() throws {
        let packet = Packet(json: Data("{}".utf8), bytes: [Data(), Data([0, 255, 1])])
        #expect(packet.framed == Data([2, 0, 0, 0, 0x7b, 0x7d, 0, 0, 0, 0, 3, 0, 0, 0, 0, 255, 1]))
        let read = try #require(Packet(framed: packet.framed))
        #expect(read.json == packet.json)
        #expect(read.bytes == packet.bytes)
        let long = Packet(json: Data(repeating: 0x20, count: 70_000))
        #expect(Packet(framed: long.framed)?.json == long.json)
    }

    @Test(arguments: [[], [2, 0, 0], [2, 0, 0, 0, 0x7b], [0, 0, 0, 0, 1], [255, 255, 255, 255, 0x7b]] as [[UInt8]])
    func aPacketCutShortIsNotRead(_ framed: [UInt8]) {
        #expect(Packet(framed: Data(framed)) == nil)
    }

    /// Signs in as far as asking for a code: the host's random bytes go in, and the request's body comes out.
    @Test func bytesGoBothWaysThroughTheDoor() throws {
        func tell(_ json: String, _ bytes: [Data] = []) throws -> (json: [String: Any], bytes: [Data]) {
            let message = Packet(json: Data(json.utf8), bytes: bytes).framed
            message.copyBytes(to: pagesRoom(Int32(message.count)), count: message.count)
            let count = pagesOn(Int32(message.count))
            let reply = try #require(count < 0 ? nil : Packet(framed: Data(bytes: pagesReply(), count: Int(count))))
            return (try #require(JSONSerialization.jsonObject(with: reply.json) as? [String: Any]), reply.bytes)
        }
        func job(_ reply: (json: [String: Any], bytes: [Data])) throws -> [String: Any] { try #require((reply.json["jobs"] as? [[String: Any]])?.first) }

        _ = try tell(#"{"v":2,"now":0,"type":"start","link":"https://app.poopalz.com/signin"}"#)
        _ = try tell(#"{"v":2,"now":0,"type":"event","id":"signin-address","event":"change","value":{"text":"maya@example.com","edit":1}}"#)
        let random = try job(tell(#"{"v":2,"now":0,"type":"event","id":"signin-send","event":"press"}"#))
        #expect(random["kind"] as? String == "random")
        let id = try #require(random["id"] as? String)
        let asked = try tell(#"{"v":2,"now":0,"type":"answer","id":"\#(id)","result":{"value":0}}"#, [Data(repeating: 0xab, count: 32)])
        let input = try #require(job(asked)["input"] as? [String: Any])
        let place = try #require(input["body"] as? Int)
        let body = try #require(JSONSerialization.jsonObject(with: asked.bytes[place]) as? [String: String])
        #expect(body == ["to": "maya@example.com", "challenge": SHA256Tests.hashed(String(repeating: "ab", count: 32))])
        #expect(pagesOn(3) == -1)
    }
}
