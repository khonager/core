from pathlib import Path

source = Path("macos/Runner/MainFlutterWindow.swift").read_text()
print("""
import Cocoa
import Foundation
import Darwin
typealias FlutterResult = (Any?) -> Void
struct FlutterError { let code, message:String; let details:Any? }
""")
print(source[source.index("class MainFlutterWindow"):source.index("  private var libraryChannel:")])
print(source[source.index("  private var scope:"):source.index("// BEGIN CORE MAC BUNDLE CHECKS")])
print(r'''
extension MainFlutterWindow {
  func test() throws {
    let prefs = UserDefaults.standard
    var saved: Any?
    func perform(_ action: String) {
      var done = false
      directory(action) { value in
        saved = value
        done = true
      }
      let deadline = Date().addingTimeInterval(8)
      while !done && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      precondition(done)
    }
    if CommandLine.arguments[1] == "initial" {
      precondition(prefs.object(forKey: storage) == nil)
      perform("restore")
      precondition(saved == nil)
      // Exercise the real Powerbox. Never script consent or change privacy settings.
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        precondition(self.picker?.prompt == "Choose Applications folder")
        self.picker?.cancel(nil)
      }
      perform("authorize")
      precondition(saved == nil && picker == nil)
      print("Native Applications panel was presented and cancelled")
      prefs.set(Data([0, 1, 2]), forKey: storage)
      perform("restore")
      precondition((saved as? FlutterError)?.code == "folder-expired")
      perform("internalFolder")
      let root = try internalFolder()
      precondition((saved as? [String:Any])?["path"] as? String == root.path)
      let test = root.appendingPathComponent("owned", isDirectory: true)
      try FileManager.default.createDirectory(at: test, withIntermediateDirectories: false)
      let link = root.appendingPathComponent("alias", isDirectory: true)
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: test)
      do { try check(link); fatalError("accepted link") } catch AccessFailure.unsafe {}
      // This bookmark points only to data already inside the QA container.
      let data = try test.bookmarkData(options: .withSecurityScope,
        includingResourceValuesForKeys: nil, relativeTo: nil)
      prefs.set(data, forKey: "fixture")
      precondition(prefs.synchronize())
      print("Rejected stale bookmark and link, persisted private choice and scoped fixture")
    } else {
      perform("restore")
      let root = try internalFolder()
      precondition((saved as? [String:Any])?["path"] as? String == root.path)
      var stale = false
      let resolved = try URL(resolvingBookmarkData: prefs.data(forKey:"fixture")!,
        options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale:&stale)
      precondition(!stale && resolved.path == root.appendingPathComponent("owned").path)
      let active = resolved.startAccessingSecurityScopedResource()
      if active { resolved.stopAccessingSecurityScopedResource() }
      print("Cold restart restored the private location and resolved the sandbox fixture. Scope active=\(active)")
    }
  }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.finishLaunching()
let window = MainFlutterWindow(contentRect:NSRect(x:60,y:60,width:640,height:580), styleMask:[.titled,.closable], backing:.buffered, defer:false)
window.makeKeyAndOrderFront(nil)
try window.test()
''')
