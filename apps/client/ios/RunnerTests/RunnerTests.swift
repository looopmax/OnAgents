import XCTest

@testable import Runner

final class RunnerTests: XCTestCase {
  func testSessionRotationAndLocalLogout() throws {
    // Isolate test items from the user's real login.
    let session = SessionKeychain(service: "dev.looopmax.onagents.test.\(UUID().uuidString)")
    defer { try? session.save(nil) }
    XCTAssertNil(try session.read())
    try session.save("temporary")
    try session.save("rotated")
    XCTAssertThrowsError(try session.save(String(repeating: "A", count: 65537)))
    XCTAssertEqual(try session.read(), "rotated")
    try session.save(nil)
    try session.save(nil)
    XCTAssertNil(try session.read())
  }

  func testOneApplicationScene() throws {
    let scene = try XCTUnwrap(
      Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest")
        as? [String: Any])
    XCTAssertEqual(scene["UIApplicationSupportsMultipleScenes"] as? Bool, false)
  }
}
