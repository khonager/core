import Cocoa
import CryptoKit
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var storage: FlutterMethodChannel?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let windowFrame = frame
    contentViewController = controller
    setFrame(windowFrame, display: true)
    contentMinSize = NSSize(width: 360, height: 480)
    RegisterGeneratedPlugins(registry: controller)

    // Match the existing Dart journal contract. Never accept a path from Dart.
    let channel = FlutterMethodChannel(
      name: "origin/storage", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "verifyDeck" && ProcessInfo.processInfo.environment["ORIGIN_SMOKE"] == "1" {
        guard let deck = call.arguments as? [String], deck.count == 2 else {
          result(false)
          return
        }
        let hashes = deck.map { text in
          SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        result(hashes == [
          "7d9b780f61c7b5d99e71e2aef6af6f09b42a90d763955f4b41864b2c289ccb7e",
          "12a69e6f2e3344fd9006ca527d616909219f77ad9cdfb795348ce5cf42e93568",
        ])
        return
      }
      guard call.method == "folder" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let manager = FileManager.default
        let support = try manager.url(
          for: .applicationSupportDirectory, in: .userDomainMask,
          appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent(
          "org.khonager.originguessr", isDirectory: true)
        try manager.createDirectory(
          at: folder, withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700])
        result(folder.path)
      } catch {
        result(FlutterError(code: "storage", message: "Local storage unavailable", details: nil))
      }
    }
    storage = channel
    super.awakeFromNib()
  }
}
