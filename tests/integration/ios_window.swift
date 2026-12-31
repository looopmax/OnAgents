// UI test target generated in a temporary directory by check_ios_peers.py.
// Attach without launching. The peer driver already has an authenticated session.
import XCTest

@MainActor
final class Window: XCTestCase {
  private let app = XCUIApplication(bundleIdentifier: "dev.looopmax.onagents.uitest")

  private func foregroundWindow() throws -> XCUIElement {
    guard app.wait(for: .runningForeground, timeout: 8) else {
      throw NSError(domain: "Missing test app", code: 1)
    }
    let window = app.windows.firstMatch
    XCTAssertTrue(window.waitForExistence(timeout: 10))
    return window
  }

  private func verify(_ window: XCUIElement, narrow: Bool) {
    let resized = NSPredicate { _, _ in
      narrow ? window.frame.width < 600 : window.frame.width >= 795
    }
    let change = XCTNSPredicateExpectation(predicate: resized, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 8), .completed)
    print("Window frame after gesture: \(window.frame)")
  }

  func testDeviceAccessibility() throws {
    _ = try foregroundWindow()
    let buttons = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "书房 Mac"))
    XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 12))
    // Query by accessibility order, never sort by coordinates or fixture ID.
    let controls = buttons.allElementsBoundByAccessibilityElement
    let expected = ["aaaaaa1", "aaaaaa2"].flatMap { id in
      ["书房 Mac · \(id) · 在线\nHarness 与智能体", "书房 Mac · \(id)\n修改设备名称"]
    }
    XCTAssertEqual(controls.map { $0.label }, expected)
    for button in controls {
      XCTAssertTrue(button.isHittable, button.label)
      print("AX settings button: \(button.label.replacingOccurrences(of: "\n", with: " / "))")
    }
  }

  func testSettingsAudit() throws {
    _ = try foregroundWindow()
    guard #available(iOS 17.0, *) else {
      return XCTFail("iOS 17 or newer required for native accessibility audits")
    }
    let buttons = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "书房 Mac"))
    XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 12))
    let region = app.scrollViews["设备与 Harness，设置详情"]
    if !region.waitForExistence(timeout: 8) {
      print(app.debugDescription)
      XCTFail("Named settings scroll region missing")
    }
    if region.exists { print("AX settings region: \(region.label)") }
    if !buttons.element(boundBy: 3).isHittable {
      app.swipeUp()
    }
    try testDeviceAccessibility()
    try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .contrast, .textClipped]) { issue in
      print("AX audit issue: \(issue.compactDescription) / \(issue.element?.label ?? "unlabeled")")
      return false
    }
    print("AX audit completed: sufficientElementDescription, trait, contrast, textClipped")
  }

  func testContinueLogin() throws {
    // Only approve this disposable simulator's loopback login fixture.
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let prompt = springboard.alerts.firstMatch
    let alert = prompt.waitForExistence(timeout: 12) ? prompt : app.alerts.firstMatch
    guard alert.exists else { throw NSError(domain: "No login confirmation", code: 1) }
    let text = alert.staticTexts.allElementsBoundByIndex.map { $0.label }.joined(separator: " ")
    guard text.localizedCaseInsensitiveContains("OnAgents"), text.contains("127.0.0.1") else {
      throw NSError(domain: "Not the fixture sign-in alert", code: 2)
    }
    let button = alert.buttons.matching(NSPredicate(
      format: "label IN %@", ["Continue", "继续", "繼續"]
    )).firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 3))
    button.tap()
  }

  func testDenyNotifications() throws {
    // This runs only for the fresh simulator created by the peer fixture.
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let prompt = springboard.alerts.firstMatch
    guard prompt.waitForExistence(timeout: 15) else {
      throw NSError(domain: "Notification prompt did not appear", code: 1)
    }
    let labels = prompt.staticTexts.allElementsBoundByIndex.map { $0.label }.joined(separator: " ")
    guard labels.contains("OnAgents"),
          labels.lowercased().contains("notification") || labels.contains("通知")
    else { throw NSError(domain: "Not the expected test app prompt", code: 2) }
    let deny = prompt.buttons.matching(NSPredicate(
      format: "label IN %@", ["Don't Allow", "Don’t Allow", "不允许", "不允許"]
    )).firstMatch
    guard deny.waitForExistence(timeout: 5) else {
      throw NSError(domain: "No explicit system refusal button", code: 2)
    }
    deny.tap()
  }

  func testNarrow() throws {
    let window = try foregroundWindow()
    XCTAssertGreaterThanOrEqual(window.frame.width, 795)
    let handle = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
      .withOffset(CGVector(dx: -10, dy: -10))
    let target = window.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.76))
    handle.press(forDuration: 0.15, thenDragTo: target, withVelocity: .slow,
                 thenHoldForDuration: 0.2)
    verify(window, narrow: true)
  }

  func testOpenNavigation() throws {
    let window = try foregroundWindow()
    XCTAssertLessThan(window.frame.width, 600)
    let menu = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "打开导航")).firstMatch
    guard menu.waitForExistence(timeout: 8) else {
      return XCTFail("Navigation is not accessible")
    }
    print("Window navigation frame: \(menu.frame)")
    menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }

  func testExpand() throws {
    let window = try foregroundWindow()
    XCTAssertLessThan(window.frame.width, 600)
    // The collapsed iPadOS window controls belong to the system. Expand the
    // traffic lights first, then press the green button to return to full size.
    let corner = window.coordinate(withNormalizedOffset: .zero)
    corner.withOffset(CGVector(dx: 42, dy: 32)).tap()
    corner.withOffset(CGVector(dx: 103, dy: 32)).tap()
    verify(window, narrow: false)
  }
}
