import AppKit
import CoreGraphics

let identifier = "dev.khonager.core"
let app = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let log = URL(fileURLWithPath: CommandLine.arguments[2])
let binary = app.appendingPathComponent("Contents/MacOS/Core")
#if arch(arm64)
let nativeCPU = 0x0100000c
#elseif arch(x86_64)
let nativeCPU = 0x01000007
#else
#error("Unsupported architecture")
#endif

func running() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        .filter { !$0.isTerminated }
}

func wait(_ seconds: Double, _ ready: () -> Bool) -> Bool {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        if ready() { return true }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
    } while ProcessInfo.processInfo.systemUptime < end
    return false
}

// PID, layer and geometry only. No capture, title access, UI scripting or AX.
func visible(_ pid: pid_t) -> Bool {
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                         kCGNullWindowID) as? [[String: Any]]
    return info?.contains { window in
        guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (window[kCGWindowLayer as String] as? Int) == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? NSNumber,
              let height = bounds["Height"] as? NSNumber else { return false }
        return width.intValue >= 500 && height.intValue >= 400 &&
            ((window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0
    } ?? false
}

func check() throws -> Bool {
    guard app.resolvingSymlinksInPath().path == app.path,
          let bundle = Bundle(url: app), bundle.bundleIdentifier == identifier,
          bundle.executableURL?.path == binary.path, running().isEmpty else {
        print("Unexpected bundle, location or existing Core process")
        return false
    }
    let launch = Process()
    launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    launch.arguments = ["-n", "--env", "CORE_SMOKE=1", "--stderr", log.path, app.path]
    let start = Date()
    try launch.run()
    guard wait(20, { !launch.isRunning }), launch.terminationStatus == 0 else {
        if launch.isRunning { launch.terminate() }
        print("LaunchServices failed to open the copied app")
        return false
    }
    guard wait(15, { !running().isEmpty }), running().count == 1,
          let core = running().first, core.processIdentifier > 0,
          core.bundleURL?.path == app.path, core.executableURL?.path == binary.path,
          let date = core.launchDate, date >= start.addingTimeInterval(-1) else {
        print("No unique new process from the requested path")
        return false
    }
    var frame = false
    var window = false
    let ready = wait(45) {
        if core.isTerminated { return true }
        frame = (try? String(contentsOf: log, encoding: .utf8))?
            .contains("Core rendered its first frame.") == true
        window = visible(core.processIdentifier)
        return core.isFinishedLaunching && frame && window
    }
    let cpu = core.executableArchitecture
    let ok = ready && !core.isTerminated && cpu == nativeCPU && frame && window
    print("LaunchServices \(app.path) CPU=\(cpu) firstFrame=\(frame) window=\(window) alive=\(!core.isTerminated)")
    if !core.isTerminated {
        _ = core.terminate()
        guard wait(10, { core.isTerminated }) else {
            print("Core did not terminate normally")
            _ = core.forceTerminate()
            return false
        }
    }
    return ok
}

do {
    if try !check() { exit(1) }
} catch {
    print("Launch check failed: \(error)")
    exit(1)
}
