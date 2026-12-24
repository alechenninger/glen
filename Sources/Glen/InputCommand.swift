extension DisplayConnection {
    var name: String {
        switch self {
        case .displayPort: "Mini DisplayPort"
        case .thunderbolt: "Thunderbolt"
        }
    }

    var selector: UInt8 {
        switch self {
        case .displayPort: 0x10
        case .thunderbolt: 0x19
        }
    }

    var other: Self { self == .displayPort ? .thunderbolt : .displayPort }
}

/// The menu, global shortcut and CLI all make the switching decision on the
/// display actor, in the same transaction as the final input read.
enum InputCommand: Equatable {
    case read
    case select(DisplayConnection)
    case switchComputer

    enum Result: Equatable, CustomStringConvertible {
        case current(VideoInput)
        case unchanged(DisplayConnection)
        case requested(DisplayConnection)

        var description: String {
            switch self {
            case .current(let input): "Video input \(input)"
            case .unchanged(let source): "\(source.name) is already selected."
            case .requested(let destination): "Requested \(destination.name)."
            }
        }
    }

    init(_ arguments: [String]) throws {
        switch arguments {
        case ["--input"]: self = .read
        case ["--input", "displayport"]: self = .select(.displayPort)
        case ["--input", "thunderbolt"]: self = .select(.thunderbolt)
        case ["--switch"]: self = .switchComputer
        default: throw BridgeError("Use --input [displayport|thunderbolt] or --switch.")
        }
    }

    func perform(on link: any InputLink, local: DisplayConnection) throws -> Result {
        let input = VideoInput(try link.read(.input))
        if self == .read { return .current(input) }
        guard let current = input.source else {
            throw BridgeError("Unknown input \(input.rawCode). Check Input Source with the Dell joystick.")
        }
        guard input.matches(local) else {
            throw BridgeError("Input \(input.rawCode) doesn’t match this Mac’s display connection.")
        }
        let destination: DisplayConnection
        if case .select(let source) = self {
            if current == source { return .unchanged(source) }
            destination = source
        } else {
            // A hidden desktop can still reach DDC. Only an explicit named
            // selection may take the display back from the other computer.
            guard current == local else {
                throw BridgeError("The Dell is showing \(current.name). Choose an input by name to take it back.")
            }
            destination = current.other
        }
        guard try !link.sharedUSB().contains(.openDisk) else {
            throw BridgeError("Eject drives connected to the Dell before switching inputs.")
        }
        // Thunderbolt can silently drop a single write. Use the same 60 ms
        // packet pair as the level controls, with one fixed destination.
        // Never recalculate the switch, retry an error or require a reply
        // after sending. Loss of the control channel is normal.
        let packet = DDC.select(destination)
        let count = local == .thunderbolt ? 2 : 1
        for _ in 0..<count {
            try Task.checkCancellation()
            try link.sendOnce(packet)
        }
        return .requested(destination)
    }
}

protocol InputLink {
    func read(_ feature: DDC) throws -> Int
    func sharedUSB() throws -> SharedUSB
    func sendOnce(_ packet: [UInt8]) throws
}
