import Foundation
import IOKit

/// Serialize the slow bus even when the UI, diagnostics and HID callbacks overlap.
/// Blocking delays here are the U3224KB's protocol timing, off the main actor.
actor Monitor {
    let identity: DisplayIdentity
    private let expected: [UInt8]
    private let desktop: DesktopDisplay?
    private var retired = false

    init(identity: DisplayIdentity, temporary: Bool = false, desktop: DesktopDisplay? = nil) {
        self.identity = identity
        expected = temporary ? identity.temporary : identity.original
        self.desktop = desktop
    }

    static func forDesktop(_ desktop: DesktopDisplay) async throws -> Monitor {
        try await Task.detached {
            try desktop.requireActive()
            let identity = try discover()
            guard desktop.matches(identity) else { throw BridgeError("The active monitor does not match the connected panel.") }
            return Monitor(identity: identity, desktop: desktop)
        }.value
    }

    func read(_ feature: DDC = .brightness) throws -> Int {
        try transaction { try $0.read(feature) }
    }

    func setAndRead(_ level: Int, for feature: DDC = .brightness) throws -> Int {
        try transaction { link in
            try link.sendTwice(feature.set(level))
            usleep(210_000)
            return try link.read(feature)
        }
    }

    func input(_ command: InputCommand) throws -> InputCommand.Result {
        guard let desktop, desktop.matches(identity) else { throw BridgeError("U3224KB inactive.") }
        let result = try transaction { try command.perform(on: $0, local: identity.connection) }
        // Reject any old slider commits already queued on this actor.
        if case .requested = result { retired = true }
        return result
    }

    static func discover() throws -> DisplayIdentity {
        let link = try Link.find()
        return try DisplayIdentity(link.bytes)
    }

    static func installTemporaryIdentity(_ identity: DisplayIdentity) throws {
        try Link.find(identity.original).override(Data(identity.temporary))
    }

    static func restoreIdentity(_ identity: DisplayIdentity) throws {
        if (try? Link.find(identity.original)) != nil { return }
        try Link.find(identity.temporary).override(nil)
    }

    /// The CLI and the menu have separate actors. Keep each complete request
    /// and reply together on the bus, even when the menu is already polling.
    private func transaction<T>(_ body: (Link) throws -> T) throws -> T {
        guard !retired else { throw BridgeError("The display input changed. Refresh the display.") }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("com.alechenninger.Glen.ddc").path
        let fd = Darwin.open(path, O_CREAT | O_RDWR | O_EXLOCK | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw BridgeError("Couldn’t lock the display connection.") }
        defer { close(fd) }
        return try body(Link.find(expected, desktop: desktop))
    }
}

/// Rediscover the service after reconfiguration. Never issue an operation to a
/// service selected by enumeration order or to another monitor of the same model.
private struct Link: InputLink {
    let service: CFTypeRef
    let bytes: [UInt8]
    let desktop: DesktopDisplay?

    static func find(_ expected: [UInt8]? = nil, desktop: DesktopDisplay? = nil) throws -> Link {
        try desktop?.requireActive()
        let api = try AV.api.get()
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == 0
        else { throw BridgeError("Display services are unavailable.") }
        defer { IOObjectRelease(iterator) }

        var matches = [Link]()
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0),
                  location.takeRetainedValue() as? String == "External",
                  let service = api.create(nil, entry)?.takeRetainedValue() else { continue }
            var data: Unmanaged<CFData>?
            guard api.copyEDID(service, &data) == 0, let data else { continue }
            let bytes = Array(data.takeRetainedValue() as Data)
            if let expected {
                guard bytes == expected else { continue }
            } else {
                guard (try? DisplayIdentity(bytes)) != nil else { continue }
            }
            matches.append(Link(service: service, bytes: bytes, desktop: desktop))
        }
        guard matches.count == 1 else {
            throw BridgeError("Expected one matching U3224KB. Found \(matches.count).")
        }
        return matches[0]
    }

    func read(_ feature: DDC) throws -> Int {
        let api = try AV.api.get()
        for attempt in 1...3 {
            do {
                try sendTwice(feature.get)
                usleep(60_000)
                try desktop?.requireActive()
                var reply = [UInt8](repeating: 0, count: 12)
                try check(api.read(service, 0x37, 0x51, &reply, 12))
                try desktop?.requireActive()
                return try feature.decode(reply)
            } catch where attempt < 3 {
                try desktop?.requireActive()
                continue
            }
        }
        throw BridgeError("The display did not reply.")
    }

    func sharedUSB() throws -> SharedUSB { try SharedUSB.current() }

    func sendTwice(_ packet: [UInt8]) throws {
        try sendOnce(packet)
        try sendOnce(packet)
    }

    func sendOnce(_ packet: [UInt8]) throws {
        let api = try AV.api.get()
        usleep(60_000)
        // A slider commit may already be queued when the desktop changes.
        // Keep this check next to each transfer, including the paired send.
        try desktop?.requireActive()
        try packet.withUnsafeBytes {
            try check(api.write(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)))
        }
    }

    func override(_ data: Data?) throws {
        let api = try AV.api.get()
        try check(api.virtualEDID(service, data == nil ? 0 : 1, data as CFData?))
    }

    private func check(_ status: IOReturn) throws {
        if status != 0 { throw BridgeError(String(format: "Display I/O failed (0x%08x).", status)) }
    }
}

// IOKit exports these functions on Apple silicon without public SDK declarations.
private struct AV {
    static let api = Result { try AV() }
    let create: @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    let copyEDID: @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    let read: @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    let write: @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeRawPointer, UInt32) -> IOReturn
    let virtualEDID: @convention(c) (CFTypeRef, UInt32, CFData?) -> IOReturn

    init() throws {
        let library = try Framework("Frameworks/IOKit")
        create = try library.symbol("IOAVServiceCreateWithService")
        copyEDID = try library.symbol("IOAVServiceCopyEDID")
        read = try library.symbol("IOAVServiceReadI2C")
        write = try library.symbol("IOAVServiceWriteI2C")
        virtualEDID = try library.symbol("IOAVServiceSetVirtualEDIDMode")
    }
}

struct Framework {
    private let handle: UnsafeMutableRawPointer

    // These handles must stay open for the lifetime of the function pointers.
    init(_ name: String) throws {
        let shortName = name.split(separator: "/").last!
        let path = "/System/Library/\(name).framework/\(shortName)"
        guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else {
            throw BridgeError("macOS is missing \(shortName).")
        }
        self.handle = handle
    }

    func symbol<T>(_ name: String) throws -> T {
        guard let pointer = dlsym(handle, name) else { throw BridgeError("macOS is missing \(name).") }
        return unsafeBitCast(pointer, to: T.self)
    }
}
