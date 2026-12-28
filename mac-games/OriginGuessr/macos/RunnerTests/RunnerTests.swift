import Cocoa
import XCTest

final class RunnerTests: XCTestCase {
  func testDevelopmentHost() {
    XCTAssertEqual(Bundle.main.bundleIdentifier, "org.khonager.originguessr")
    XCTAssertEqual(Bundle.main.executableURL?.lastPathComponent, "OriginGuessr")
    XCTAssertEqual(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, "1.0.0")
    XCTAssertEqual(Bundle.main.infoDictionary?["CFBundleVersion"] as? String, "1")
    XCTAssertEqual(Bundle.main.infoDictionary?["LSMinimumSystemVersion"] as? String, "13.0")
  }
}
