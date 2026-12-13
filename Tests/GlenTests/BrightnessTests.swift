import Foundation
import Testing
@testable import Glen

@Test func dellPackets() throws {
    #expect(DDC.brightness.get == [0x82, 1, 0x10, 0xac])
    #expect(try DDC.brightness.set(69) == [0x84, 3, 0x10, 0, 69, 0xed])
    #expect(throws: BridgeError.self) { try DDC.brightness.set(-1) }
    #expect(throws: BridgeError.self) { try DDC.brightness.set(101) }
    let reply: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 0, 100, 0, 70, 0x86, 0]
    #expect(try DDC.brightness.decode(reply) == 70)
    #expect(try DDC.brightness.decode(Array(reply.dropLast())) == 70)
    #expect(throws: BridgeError.self) { try DDC.brightness.decode([0x6e, 0x80, 0xbe]) }
    #expect(throws: BridgeError.self) { try DDC.brightness.decode(Array(reply.prefix(10))) }
    var corrupt = reply
    corrupt[9] = 0
    #expect(throws: BridgeError.self) { try DDC.brightness.decode(corrupt) }
    for (index, value) in [(0, 0x6f), (1, 0x87), (2, 3), (3, 1), (4, 0x12), (6, 1), (7, 0), (8, 1), (9, 101)] {
        var invalid = reply
        invalid[index] = UInt8(value)
        invalid[10] = invalid.prefix(10).reduce(0x50, ^)
        #expect(throws: BridgeError.self) { try DDC.brightness.decode(invalid) }
    }
}

@Test func absoluteHIDLevels() throws {
    for level in 0...100 {
        #expect(try BrightnessReport.decode(BrightnessReport.encode(level)) == level)
    }
    #expect(BrightnessReport.encode(70) == Data([0x10, 0x58, 0x1b]))
    #expect(try BrightnessReport.decode(Data([0x10, 0x57, 0x1b])) == 70)
    for bytes in [[0x10], [0x11, 0, 0], [0x10, 0x11, 0x27], [0x10, 0, 0, 0]] {
        #expect(throws: BridgeError.self) { try BrightnessReport.decode(Data(bytes.map(UInt8.init))) }
    }
}

@Test func joystickAndSliderShareOneLevel() {
    var sync = BrightnessState(initial: 70)
    #expect(sync.nextWrite() == nil)
    #expect(sync.observe(71) == 71)
    sync.request(71)
    #expect(sync.nextWrite() == nil)
    sync.request(48)
    sync.request(50)
    #expect(sync.nextWrite() == 50)
    sync.request(60)
    #expect(sync.observe(50) == nil)
    #expect(sync.displayed == 60)
    #expect(sync.nextWrite() == 60)
    #expect(sync.observe(60) == nil)
    #expect(sync.observe(62) == 62)
    #expect(sync.nextWrite() == nil)
}

@Test func staleReadAndRejectedWrite() {
    var sync = BrightnessState(initial: 70)
    sync.request(30)
    #expect(sync.observe(70) == nil)
    #expect(sync.nextWrite() == 30)
    #expect(sync.observe(70) == 70)
    #expect(sync.nextWrite() == nil)
    sync.request(40)
    sync.disconnect()
    #expect(sync.nextWrite() == nil)
    #expect(sync.displayed == 70)
}

@Test func temporaryIdentityPreservesTimingAndColorData() throws {
    let original = displayBytes()
    let device = try DisplayIdentity(original)
    #expect(device.hidSerial == "1234ABCD")
    let temporary = device.temporary
    #expect(temporary[8..<12].elementsEqual([0x06, 0x10, 0x27, 0x92]))
    #expect(temporary.prefix(128).reduce(0, &+) == 0)
    #expect(original.indices.filter { original[$0] != temporary[$0] } == [8, 9, 10, 11, 127])
    #expect(throws: BridgeError.self) { try DisplayIdentity(temporary) }
    #expect(throws: BridgeError.self) { try DisplayIdentity(Array(original.prefix(128))) }
    for index in [0, 8, 10, 59, 127, 129] {
        var altered = original
        altered[index] ^= 1
        if index < 127 { altered[127] = 0 &- altered.prefix(127).reduce(0, &+) }
        #expect(throws: BridgeError.self) { try DisplayIdentity(altered) }
    }
}

// A synthetic base block with a monitor name and a second block to protect.
func displayBytes() -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: 256)
    bytes[0..<16] = [0,255,255,255,255,255,255,0,0x10,0xac,0xb0,0x42,0xcd,0xab,0x34,0x12]
    bytes[57] = 0xfc
    bytes.replaceSubrange(59..<71, with: "DELL U3224KB".utf8)
    bytes[126] = 1
    bytes[127] = 0 &- bytes.prefix(127).reduce(0, &+)
    bytes[128] = 2
    bytes[255] = 254
    return bytes
}
