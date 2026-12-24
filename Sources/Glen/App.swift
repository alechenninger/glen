import Foundation

@main
struct Glen {
    @MainActor static func main() {
        if CommandLine.arguments.count == 1 {
            // Start the app's run loop outside any Swift concurrency task.
            MenuApp.main()
            return
        }
        Task { await runCommand() }
        dispatchMain()
    }

    @MainActor private static func runCommand() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            switch arguments {
            case ["--guard"]: try await Rollback.watch()
            case ["--status"]:
                if let desktop = DesktopDisplay.currentDell() {
                    try await Experiment(desktop: desktop).status()
                } else {
                    print("Dell U3224KB · Display inactive. Skipped hardware queries.")
                }
            case let args where args.first == "--input" || args.first == "--switch":
                let command = try InputCommand(args)
                guard let desktop = DesktopDisplay.currentDell() else { throw BridgeError("U3224KB inactive.") }
                let monitor = try await Monitor.forDesktop(desktop)
                let result = try await monitor.input(command)
                print(result)
                if command == .read {
                    print("Local connection \(monitor.identity.connection.name)")
                    print(try SharedUSB.current())
                }
            case ["--video-errors"]:
                let report = try await VideoReport.recent(since: .distantPast)
                let local = DateFormatter()
                local.locale = Locale(identifier: "en_US_POSIX")
                local.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS Z"
                print("USB video errors in the last hour · \(report.errors.count)")
                for event in report.errors {
                    print(local.string(from: event))
                }
                if let format = report.lastFormat, let started = report.lastFormatTime {
                    print("Last logged format · \(format) at \(local.string(from: started))")
                } else {
                    print("No stream format logged in the last hour.")
                }
            case ["--camera-status"]:
                let settings = try await Webcam().read()
                print("U3224KB webcam · \(settings.linkSpeed) bits/s")
                for control in CameraControl.allCases {
                    guard let setting = settings[control] else {
                        print("\(control) unavailable")
                        continue
                    }
                    print("\(control) \(setting.current) · \(setting.range) step \(setting.step) · writable \(setting.writable)")
                }
            case ["--test-contrast"]: try await Experiment().testContrast()
            case ["--test-ddc"]: try await Experiment().run(native: false, test: true)
            case ["--test-native"]: try await Experiment().run(native: true, test: true)
            case ["--bridge"]: try await Experiment().run(native: true, test: false)
            default: throw BridgeError("Use --input [displayport|thunderbolt], --switch, --status, --camera-status, --video-errors, --test-ddc, --test-contrast, --test-native or --bridge.")
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
