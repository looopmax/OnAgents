// Only press the unique fixture button in a verified open-panel window.
// The runner uses existing Accessibility permission and does not send keys.
import AppKit
import ApplicationServices

guard CommandLine.arguments.count == 5,
      let pid = Int32(CommandLine.arguments[1]),
      let sheet = CGWindowID(CommandLine.arguments[3]),
      let parent = CGWindowID(CommandLine.arguments[4]) else { exit(1) }
let nonce = CommandLine.arguments[2]
guard nonce.range(of: "^[a-f0-9]{16}$", options: .regularExpression) != nil,
      let running = NSRunningApplication(processIdentifier: pid),
      running.bundleIdentifier == "local.onagents.bookmark" + nonce,
      running.executableURL?.path.hasPrefix("/private/tmp/oa-bookmark-") == true,
      AXIsProcessTrusted(), sheet != parent else { exit(2) }

func frame(_ number: CGWindowID) -> CGRect? {
  guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String: Any]],
        let item = rows.first(where: { ($0[kCGWindowNumber as String] as? UInt32) == number }),
        item[kCGWindowOwnerPID as String] as? pid_t == pid,
        item[kCGWindowIsOnscreen as String] as? Bool == true,
        let rect = item[kCGWindowBounds as String] as? NSDictionary else { return nil }
  return CGRect(dictionaryRepresentation: rect)
}

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
  var result: CFTypeRef?
  guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
  return result
}

_ = running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
let system = AXUIElementCreateSystemWide()
let prompt = "Approve fixture " + nonce
let deadline = Date().addingTimeInterval(8)
var appHits = 0
var serviceHits = 0
var buttonHits = 0
repeat {
  // The native app already checked the exact directory and sheet parent.
  // Apple exposes remote Open panels through AX hit-testing. Query only the
  // bottom action row of the two verified fixture-owned WindowServer IDs.
  guard let bounds = frame(sheet), frame(parent) != nil else {
    // WindowServer can publish the sheet before it finishes appearing.
    Thread.sleep(forTimeInterval: 0.1)
    continue
  }
  for dx in [35, 65, 95, 130] {
    for dy in [18, 30, 40] {
      var hit: AXUIElement?
      let x = Float(bounds.maxX) - Float(dx), y = Float(bounds.maxY) - Float(dy)
      guard AXUIElementCopyElementAtPosition(system, x, y, &hit) == .success, let hit else { continue }
      var owner: pid_t = 0
      guard AXUIElementGetPid(hit, &owner) == .success else { continue }
      if owner == pid {
        appHits += 1
      } else if NSRunningApplication(processIdentifier: owner)?.bundleIdentifier ==
                  "com.apple.appkit.xpc.openAndSavePanelService" {
        serviceHits += 1
      } else {
        continue
      }
      guard attribute(hit, kAXRoleAttribute) as? String == kAXButtonRole else { continue }
      buttonHits += 1
      guard [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
              .contains(where: { attribute(hit, $0) as? String == prompt }),
            attribute(hit, kAXEnabledAttribute) as? Bool == true else { continue }
      guard AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success else { exit(4) }
      print("PASS selected the uniquely labeled fixture button of the real native open panel")
      exit(0)
    }
  }
  Thread.sleep(forTimeInterval: 0.2)
} while Date() < deadline
print("Scoped panel confirmation unavailable (app hits \(appHits), service hits \(serviceHits), buttons \(buttonHits))")
exit(5)
