import Cocoa
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow {
  private var granted: URL?
  private var picker: NSOpenPanel?
  private let bookmark = "core.userApplications.v1"
  private var libraryChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let frame = self.frame
    self.contentViewController = controller
    self.setFrame(frame, display: true)
    self.minSize = NSSize(width: 570, height: 540)
    RegisterGeneratedPlugins(registry: controller)
    let channel = FlutterMethodChannel(
      name: "dev.khonager.core/mac", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let window = self else { result(nil); return }
      switch call.method {
      case "firstFrame":
        if ProcessInfo.processInfo.environment["CORE_SMOKE"] == "1" {
          FileHandle.standardError.write(Data("Core rendered its first frame.\n".utf8))
        }
        result(nil)
      case "restore", "authorize", "internalFolder", "checkFolder":
        window.directory(call.method, result)
      case "inspect", "mark":
        MacInspect.handle(call, window.granted, result)
      case "idle", "launch":
        guard let path = call.arguments as? String, let apps = window.granted else {
          result(false); return
        }
        let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let parent = url.deletingLastPathComponent().path
        let managed = parent == apps.path + "/Core Library"
        let recovery = parent.hasPrefix(apps.path + "/.core-managed/") &&
          parent.hasSuffix("/previous")
        guard url.path == path, url.pathExtension == "app",
              url.resolvingSymlinksInPath().path == path,
              managed || (call.method == "idle" && (recovery || path == apps.path + "/Core.app"))
        else { result(false); return }
        let workspace = NSWorkspace.shared
        if call.method == "idle" {
          let busy = workspace.runningApplications.contains { app in
            app.bundleURL?.resolvingSymlinksInPath().path == path &&
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
          }
          result(!busy)
        } else {
          let configuration = NSWorkspace.OpenConfiguration()
          let identifier = Bundle(url: url)?.bundleIdentifier
          let otherCopy = workspace.runningApplications.contains { app in
            identifier != nil && app.bundleIdentifier == identifier &&
              app.bundleURL?.resolvingSymlinksInPath().path != path
          }
          guard !otherCopy else { result(false); return }
          workspace.openApplication(at: url, configuration: configuration) { app, error in
            DispatchQueue.main.async {
              result(error == nil && app?.bundleURL?.resolvingSymlinksInPath().path == path)
            }
          }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
    libraryChannel = channel
    super.awakeFromNib()
  }

  // An open-panel grant is already active. Only resolved bookmarks need an
  // explicit start/stop pair. A failed selection must not revoke a good one.
  private var scope: URL?
  private var kind: String?
  private var persistent = true
  private let storage = "core.installLocation.v2"
  private enum AccessFailure: String, Error {
    case location, locked, unsafe, expired, busy
  }

  private func homeFolder() throws -> URL {
    guard let pwd = getpwuid(getuid()), let dir = pwd.pointee.pw_dir else {
      throw AccessFailure.location
    }
    return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
  }

  private func check(_ url: URL, create: Bool = false) throws {
    let fm = FileManager.default
    var info = stat()
    if lstat(url.path, &info) != 0 {
      guard errno == ENOENT, create else { throw AccessFailure.locked }
      try fm.createDirectory(at: url, withIntermediateDirectories: false,
                             attributes: [.posixPermissions: 0o700])
      guard lstat(url.path, &info) == 0 else { throw AccessFailure.locked }
    }
    guard info.st_mode & S_IFMT == S_IFDIR,
          url.resolvingSymlinksInPath().path == url.path else { throw AccessFailure.unsafe }
    // Never adopt another account's managed install or a shared writable
    // staging area, even when the selected Applications folder is shared.
    if create && (info.st_uid != getuid() || info.st_mode & 0o022 != 0) {
      throw AccessFailure.unsafe
    }
  }

  private func probe(_ apps: URL) throws {
    try check(apps)
    for name in [".core-managed", "Core Library"] {
      let dir = apps.appendingPathComponent(name, isDirectory: true)
      try check(dir, create: true)
      let test = dir.appendingPathComponent(".core-test-\(UUID().uuidString)")
      let file = Darwin.open(test.path, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY, 0o600)
      guard file >= 0 else { throw AccessFailure.locked }
      Darwin.close(file)
      guard unlink(test.path) == 0 else { throw AccessFailure.locked }
    }
  }

  private func internalFolder() throws -> URL {
    // Only the app's own sandbox can be used without a Powerbox grant.
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let folder = support.appendingPathComponent("Core", isDirectory: true)
    try check(folder, create: true)
    let apps = folder.appendingPathComponent("Applications", isDirectory: true)
    try check(apps, create: true)
    return apps
  }

  private func remember(_ url: URL, _ choice: String, scoped: Bool, saved: Bool) {
    scope?.stopAccessingSecurityScopedResource()
    scope = scoped ? url : nil
    granted = url
    kind = choice
    persistent = saved
  }

  private func accept(_ url: URL, restored: Bool, stale: Bool) throws {
    let user = try homeFolder().appendingPathComponent("Applications", isDirectory: true)
    guard url.isFileURL, url.path == user.path || url.path == "/Applications",
          url.standardizedFileURL.path == url.path else { throw AccessFailure.location }
    if restored && !url.startAccessingSecurityScopedResource() { throw AccessFailure.expired }
    do { try probe(url) } catch {
      if restored { url.stopAccessingSecurityScopedResource() }
      throw error
    }
    var saved = restored && !stale
    if !saved {
      // Store the actual security-scoped bookmark, never just the pathname.
      // Some ad hoc profiles can use the live grant but cannot persist it.
      if let data = try? url.bookmarkData(options: .withSecurityScope,
        includingResourceValuesForKeys: nil, relativeTo: nil) {
        let prefs = UserDefaults.standard
        prefs.set(data, forKey: storage)
        saved = prefs.data(forKey: storage) == data
      }
    }
    remember(url, url.path == "/Applications" ? "shared" : "home",
             scoped: restored, saved: saved)
  }

  private func directory(_ action: String, _ result: @escaping FlutterResult) {
    let prefs = UserDefaults.standard
    func fail(_ error: Error) {
      let code = (error as? AccessFailure)?.rawValue ?? "locked"
      result(FlutterError(code: "folder-" + code, message: "Folder unavailable.", details: nil))
    }
    func ready() {
      guard let url = self.granted, let name = self.kind else { result(nil); return }
      result(["path": url.path, "kind": name, "persistent": self.persistent] as [String: Any])
    }
    do {
      guard picker == nil else { throw AccessFailure.busy }
      if action == "checkFolder" {
        guard let current = granted else { throw AccessFailure.expired }
        try probe(current)
        ready()
        return
      }
      if action == "internalFolder" ||
          (action == "restore" && prefs.string(forKey: storage) == "internal") {
        let url = try internalFolder()
        try probe(url)
        prefs.set("internal", forKey: storage)
        remember(url, "internal", scoped: false, saved: true)
        ready()
        return
      }
      if action == "restore" {
        guard let data = prefs.data(forKey: storage) ?? prefs.data(forKey: bookmark) else {
          result(nil); return
        }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data,
              options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil,
              bookmarkDataIsStale: &stale) else { throw AccessFailure.expired }
        try accept(url, restored: true, stale: stale)
        ready()
        return
      }
      let panel = NSOpenPanel()
      let home = try homeFolder()
      let apps = home.appendingPathComponent("Applications", isDirectory: true)
      panel.canChooseDirectories = true
      panel.canChooseFiles = false
      panel.canCreateDirectories = true
      panel.allowsMultipleSelection = false
      panel.resolvesAliases = false
      panel.directoryURL = FileManager.default.fileExists(atPath: apps.path) ? apps : home
      panel.prompt = "Choose Applications folder"
      panel.message = "Choose Applications in your home folder (⇧⌘H), or the shared Applications folder if writable."
      picker = panel
      panel.beginSheetModal(for: self) { response in
        self.picker = nil
        guard response == .OK, let selected = panel.url else { result(nil); return }
        do {
          try self.accept(selected, restored: false, stale: false)
          ready()
        } catch { fail(error) }
      }
    } catch { fail(error) }
  }

  deinit { scope?.stopAccessingSecurityScopedResource() }
}
// BEGIN CORE MAC BUNDLE CHECKS
import Darwin
import Foundation
import Security

// The native smoke test compiles these exact checks in an isolated home.
enum MacBundleChecks {
  enum Failure: Error { case invalidBundle, metadata }
  static let receipt = "dev.khonager.core.managed"

  static func attribute(_ path: String, _ name: String) -> String? {
    var buffer = [UInt8](repeating: 0, count: 1024)
    let n = getxattr(path, name, &buffer, 1024, 0, XATTR_NOFOLLOW)
    guard n > 0 else { return nil }
    return String(bytes: buffer.prefix(n), encoding: .utf8)
  }

  static func set(_ path: String, _ name: String, _ value: String) throws {
    let bytes = Array(value.utf8)
    let status = bytes.withUnsafeBytes {
      setxattr(path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
    }
    guard status == 0 else { throw Failure.metadata }
  }

  static func mark(_ path: String, _ entry: String) throws {
    guard entry.range(of: "^[a-z][a-z0-9-]{1,40}:[0-9]{1,10}:[0-9a-f]{64}$",
                      options: .regularExpression) != nil else { throw Failure.metadata }
    // Respect any stronger quarantine automatically attached by App Sandbox.
    if attribute(path, "com.apple.quarantine") == nil {
      let time = String(Int(Date().timeIntervalSince1970), radix: 16)
      try set(path, "com.apple.quarantine", "0083;\(time);Core;\(UUID().uuidString)")
    }
    try set(path, receipt, entry)
  }

  static func inspect(_ path: String) throws -> [String: String] {
    var code: SecStaticCode?
    let url = URL(fileURLWithPath: path, isDirectory: true)
    let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures)
      | UInt32(kSecCSCheckNestedCode) | UInt32(kSecCSStrictValidate))
    guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess,
          let bundle = code,
          SecStaticCodeCheckValidity(bundle, flags, nil) == errSecSuccess
    else { throw Failure.invalidBundle }

    // Bundle caches by path and can return the previous version after a swap.
    let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
    guard let fields = try PropertyListSerialization.propertyList(
      from: data, options: [], format: nil) as? [String: Any] else {
      throw Failure.invalidBundle
    }
    var out = [String: String]()
    for key in ["CFBundleIdentifier", "CFBundleExecutable", "CFBundlePackageType",
                "CFBundleVersion", "CFBundleShortVersionString"] {
      guard let field = fields[key] as? String else { throw Failure.invalidBundle }
      out[key] = field
    }
    out["receipt"] = attribute(path, receipt)
    return out
  }
}
// END CORE MAC BUNDLE CHECKS

enum MacInspect {
  static func handle(_ call: FlutterMethodCall, _ granted: URL?, _ result: @escaping FlutterResult) {
    let mark = call.method == "mark"
    guard let args = call.arguments as? [String: String], let path = args["path"],
          let apps = granted else {
      result(FlutterError(code: "mac-path", message: "Missing application directory.", details: nil))
      return
    }
    let root = apps.path + "/"
    let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
    let primary = parent == apps.path + "/Core Library" || path == root + "Core.app"
    let managed = parent.hasPrefix(root + ".core-managed/") &&
      (parent.contains("/staging-") || parent.hasSuffix("/previous"))
    guard (primary || managed), path.hasPrefix(root),
          URL(fileURLWithPath: path).resolvingSymlinksInPath().path == path,
          path.hasSuffix(".app"),
          (!mark || (path.hasPrefix(root + ".core-managed/") && path.contains("/staging-"))) else {
      result(FlutterError(code: "mac-path", message: "Invalid application directory.", details: nil))
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        if mark {
          try MacBundleChecks.mark(path, args["receipt"] ?? "")
          DispatchQueue.main.async { result(true) }
        } else {
          if apps.path == "/Applications" {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == getuid() else {
              throw MacBundleChecks.Failure.metadata
            }
          }
          let fields = try MacBundleChecks.inspect(path)
          DispatchQueue.main.async { result(fields) }
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "mac-verify", message: "Unable to verify the application.", details: nil))
        }
      }
    }
  }
}
