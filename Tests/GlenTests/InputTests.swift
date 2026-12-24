import Testing
@testable import Glen

@Test func inputCommandOnlyAcceptsNamedSources() throws {
    #expect(try InputCommand(["--input"]) == .read)
    #expect(try InputCommand(["--input", "displayport"]) == .select(.displayPort))
    #expect(try InputCommand(["--input", "thunderbolt"]) == .select(.thunderbolt))
    #expect(try InputCommand(["--switch"]) == .switchComputer)
    for args in [["--switch", "now"], ["--input", "hdmi"], ["--input", "0x10"],
                 ["--input", "thunderbolt", "displayport"], ["--brightness"], []] {
        #expect(throws: BridgeError.self) { try InputCommand(args) }
    }
}

@Test func readOnlyInputReportsBothBytesAndNeverSelects() throws {
    let link = MemoryInputLink(0x1919)
    #expect(try InputCommand.read.perform(on: link, local: .thunderbolt) == .current(VideoInput(0x1919)))
    #expect(try InputCommand.select(.thunderbolt).perform(on: link, local: .thunderbolt) == .unchanged(.thunderbolt))
    link.code = 0x1019
    #expect(try InputCommand.read.perform(on: link, local: .thunderbolt) == .current(VideoInput(0x1019)))
    #expect(link.reads == [.input, .input, .input])
    #expect(link.packets.isEmpty)
    link.code = 0x1111
    let unknown = try InputCommand.read.perform(on: link, local: .thunderbolt)
    #expect(unknown.description == "Video input Unknown · 0x1111")
}

@Test func switchChoosesOnceAndPairsOnlyTheThunderboltTransport() throws {
    let link = MemoryInputLink(0x1919)
    let toDP: [UInt8] = [0x84, 0x03, 0x60, 0, 0x10, 0xc8]
    let toTB: [UInt8] = [0x84, 0x03, 0x60, 0, 0x19, 0xc1]
    #expect(try InputCommand.switchComputer.perform(on: link, local: .thunderbolt) == .requested(.displayPort))
    #expect(link.packets == [toDP, toDP])
    #expect(link.reads == [.input])
    link.code = 0x1010
    #expect(try InputCommand.select(.thunderbolt).perform(on: link, local: .displayPort) == .requested(.thunderbolt))
    #expect(link.packets == [toDP, toDP, toTB])
    #expect(link.reads == [.input, .input])
}

@Test func neverSwitchFromAMissingAmbiguousOrDifferentInput() {
    for code in [nil, 0, 0x1019, 0x1110, 0x1111, 0x0019, 0x1010] {
        let link = MemoryInputLink(code)
        for command in [InputCommand.switchComputer, .select(.thunderbolt)] {
            #expect(throws: BridgeError.self) { try command.perform(on: link, local: .thunderbolt) }
        }
        #expect(link.packets.isEmpty)
    }
}

@Test(arguments: [DisplayConnection.displayPort, .thunderbolt])
func bothMacsCanReadTheOtherInputWhileStillOnline(local: DisplayConnection) throws {
    let link = MemoryInputLink(local == .displayPort ? 0x1019 : 0x1910)
    let expected = local == .displayPort ? "Video input Thunderbolt · 0x1019" : "Video input Mini DisplayPort · 0x1910"
    #expect(try InputCommand.read.perform(on: link, local: local).description == expected)
    #expect(throws: BridgeError.self) { try InputCommand.switchComputer.perform(on: link, local: local) }
    #expect(throws: BridgeError.self) { try InputCommand.select(local).perform(on: link, local: local.other) }
    #expect(link.packets.isEmpty)
    #expect(try InputCommand.select(local.other).perform(on: link, local: local) == .unchanged(local.other))
    #expect(try InputCommand.select(local).perform(on: link, local: local) == .requested(local))
    let packet = DDC.select(local)
    #expect(link.packets == (local == .thunderbolt ? [packet, packet] : [packet]))
}

@Test(arguments: [1, 2])
func failedInputTransferIsNeverRetried(failure: Int) {
    let link = MemoryInputLink(0x1919)
    link.failSendAt = failure
    #expect(throws: BridgeError.self) { try InputCommand.switchComputer.perform(on: link, local: .thunderbolt) }
    #expect(link.packets.count == failure)
    #expect(link.packets.allSatisfy { $0 == DDC.select(.displayPort) })
    #expect(link.reads == [.input])
}

@Test func openStorageOnTheDellBlocksSwitchingButNotStatusOrNoOpSelection() throws {
    let link = MemoryInputLink(0x1919)
    link.usb = SharedUSB(on: [[.audio, .keyboard], [.webcam, .openDisk]])
    #expect(throws: BridgeError.self) { try InputCommand.switchComputer.perform(on: link, local: .thunderbolt) }
    #expect(throws: BridgeError.self) { try InputCommand.select(.displayPort).perform(on: link, local: .thunderbolt) }
    #expect(try InputCommand.read.perform(on: link, local: .thunderbolt) == .current(VideoInput(0x1919)))
    #expect(try InputCommand.select(.thunderbolt).perform(on: link, local: .thunderbolt) == .unchanged(.thunderbolt))
    #expect(link.packets.isEmpty)
}

@Test func failedUSBInspectionBlocksOnlyAChangeOfInput() throws {
    let link = MemoryInputLink(0x1010)
    link.usb = nil
    #expect(try InputCommand.read.perform(on: link, local: .displayPort) == .current(VideoInput(0x1010)))
    #expect(try InputCommand.select(.displayPort).perform(on: link, local: .displayPort) == .unchanged(.displayPort))
    #expect(throws: BridgeError.self) { try InputCommand.switchComputer.perform(on: link, local: .displayPort) }
    #expect(link.packets.isEmpty)
}

@Test func unrelatedUSBStorageAndMissingWebcamDoNotPreventSwitching() throws {
    let link = MemoryInputLink(0x1010)
    link.usb = SharedUSB(on: [[.openDisk], [.audio, .keyboard]])
    #expect(link.usb == [.audio, .keyboard])
    #expect(try InputCommand.switchComputer.perform(on: link, local: .displayPort) == .requested(.thunderbolt))
    #expect(link.packets.count == 1)
}

final class MemoryInputLink: InputLink {
    var code: Int?
    var failSendAt: Int?
    var usb: SharedUSB? = []
    private(set) var reads = [DDC]()
    private(set) var packets = [[UInt8]]()

    init(_ code: Int?) { self.code = code }

    func sharedUSB() throws -> SharedUSB {
        guard let usb else { throw BridgeError("USB devices changed.") }
        return usb
    }

    func read(_ feature: DDC) throws -> Int {
        reads.append(feature)
        guard let code, feature == .input else { throw BridgeError("No input reply.") }
        return code
    }

    func sendOnce(_ packet: [UInt8]) throws {
        packets.append(packet)
        if failSendAt == packets.count { throw BridgeError("Disconnected during input transfer.") }
    }
}
