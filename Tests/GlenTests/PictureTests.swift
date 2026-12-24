import Testing
@testable import Glen

@Test func contrastRequiresItsOwnPercentageReply() throws {
    #expect(DDC.contrast.get == [0x82, 1, 0x12, 0xae])
    let reply: [UInt8] = [0x6e, 0x88, 2, 0, 0x12, 0, 0, 100, 0, 100, 0xa6, 0]
    #expect(try DDC.contrast.decode(reply) == 100)
    #expect(throws: BridgeError.self) { try DDC.brightness.decode(reply) }
    let badMaximum: [UInt8] = [0x6e, 0x88, 2, 0, 0x12, 0, 0, 99, 0, 99, 0xa6]
    #expect(throws: BridgeError.self) { try DDC.contrast.decode(badMaximum) }
}

@Test func inputPreservesBothBytesAndCannotBeWrittenAsALevel() throws {
    #expect(DDC.input.get == [0x82, 1, 0x60, 0xdc])
    let reply: [UInt8] = [0x6e, 0x88, 2, 0, 0x60, 0, 0, 0, 0x19, 0x19, 0xd4]
    let value = try DDC.input.decode(reply)
    #expect(value == 0x1919)
    #expect(VideoInput(value).name == "Thunderbolt")
    #expect(VideoInput(0x1019).rawCode == "0x1019")
    #expect(VideoInput(0x1019).menuTitle == "Thunderbolt")
    #expect(VideoInput(0x1010).menuTitle == "Mini DisplayPort")
    #expect(VideoInput(0x1910).menuTitle == "Mini DisplayPort")
    #expect(VideoInput(0x1119).menuTitle == "Unknown · 0x1119")
    #expect(VideoInput(0x1119).name == "0x1119")
    #expect(VideoInput(value).menuTitle == "Thunderbolt")
    #expect(throws: BridgeError.self) { try DDC.input.set(0x19) }
    #expect(throws: BridgeError.self) { try DDC.input.decode(Array(reply.dropLast())) }
}

@Test func contrastWritesAreBounded() throws {
    #expect(try DDC.contrast.set(99) == [0x84, 3, 0x12, 0, 99, 0xc9])
    #expect(throws: BridgeError.self) { try DDC.contrast.set(101) }
    #expect(throws: BridgeError.self) { try DDC.contrast.set(-1) }
}

@Test func preserveFirmwareCodeWithoutGuessingReleaseName() throws {
    let reply: [UInt8] = [0x6e, 0x88, 2, 0, 0xc9, 1, 255, 255, 0x41, 7, 0x3a, 0x29]
    #expect(try DDC.firmware.decode(reply) == 0x4107)
    #expect(throws: BridgeError.self) { try DDC.firmware.set(0) }
    #expect(throws: BridgeError.self) { try DDC.brightness.decode(reply) }
}
