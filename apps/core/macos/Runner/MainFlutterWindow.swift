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
      case "restore", "authorize":
        window.directory(call.method == "authorize", result)
      case "inspect", "mark":
        MacInspect.handle(call, result)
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

  // HOME is the application container. Request access through the system panel,
  // then remember only the user's own Applications directory.
  private func directory(_ prompt: Bool, _ result: @escaping FlutterResult) {
    if let url = granted { result(url.deletingLastPathComponent().path); return }
    guard let pwd = getpwuid(getuid()), let dir = pwd.pointee.pw_dir else {
      result(nil); return
    }
    let home = URL(fileURLWithPath: String(cString: dir), isDirectory: true)
    let apps = home.appendingPathComponent("Applications", isDirectory: true)
    let prefs = UserDefaults.standard
    func grant(_ selected: URL, save: Bool) -> Bool {
      guard selected.standardizedFileURL.path == apps.path,
            selected.resolvingSymlinksInPath().path == apps.path,
            selected.startAccessingSecurityScopedResource() else { return false }
      if save {
        guard let data = try? selected.bookmarkData(options: .withSecurityScope,
          includingResourceValuesForKeys: nil, relativeTo: nil) else {
          selected.stopAccessingSecurityScopedResource(); return false
        }
        prefs.set(data, forKey: bookmark)
      }
      granted = selected
      return true
    }
    var stale = false
    if let data = prefs.data(forKey: bookmark),
       let saved = try? URL(resolvingBookmarkData: data,
          options: [.withSecurityScope, .withoutUI], relativeTo: nil,
          bookmarkDataIsStale: &stale),
       grant(saved, save: stale) {
      result(home.path); return
    }
    guard prompt, picker == nil else { result(nil); return }
    let panel = NSOpenPanel()
    picker = panel
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = home
    panel.prompt = "Use Applications"
    panel.message = "Choose or create the Applications folder in your home folder. Core will manage its own app and the Core Library folder there."
    panel.beginSheetModal(for: self) { response in
      self.picker = nil
      guard response == .OK, let selected = panel.url,
            selected.standardizedFileURL.path == apps.path,
            let data = try? selected.bookmarkData(options: .withSecurityScope,
                includingResourceValuesForKeys: nil, relativeTo: nil),
            let scoped = try? URL(resolvingBookmarkData: data,
                options: [.withSecurityScope, .withoutUI], relativeTo: nil,
                bookmarkDataIsStale: &stale),
            grant(scoped, save: true)
      else { result(nil); return }
      result(home.path)
    }
  }

  deinit { granted?.stopAccessingSecurityScopedResource() }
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
  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let mark = call.method == "mark"
    guard let args = call.arguments as? [String: String], let path = args["path"],
          let userHome = getpwuid(getuid())?.pointee.pw_dir else {
      result(FlutterError(code: "mac-path", message: "Missing application directory.", details: nil))
      return
    }
    let root = String(cString: userHome) + "/Applications/"
    guard path.hasPrefix(root),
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
