// Only press the unique fixture button in a verified open-panel window.
// The runner uses existing Accessibility permission and does not send keys.
import AppKit
import ApplicationServices

guard CommandLine.arguments.count == 6, ["file", "model", "directory"].contains(CommandLine.arguments[5]),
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
// Visit only the verified panel service or the fixture's own process. Select
// the exact unique fixture row before attempting the normal confirmation.
func selectFile(_ bounds: CGRect) -> Bool {
  let name = "A-" + nonce
  for y in stride(from: bounds.minY + 82, to: min(bounds.minY + 254, bounds.maxY - 64), by: 12) {
    for x in stride(from: bounds.minX + 135, to: bounds.maxX - 30, by: 52) {
      var hit: AXUIElement?
      guard AXUIElementCopyElementAtPosition(system, Float(x), Float(y), &hit) == .success,
            let hit else { continue }
      var owner: pid_t = 0
      guard AXUIElementGetPid(hit, &owner) == .success,
            owner == pid || NSRunningApplication(processIdentifier: owner)?.bundleIdentifier ==
                "com.apple.appkit.xpc.openAndSavePanelService" else { continue }
      let matches = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains {
        guard let label = attribute(hit, $0) as? String else { return false }
        return label == name || label == name + (CommandLine.arguments[5] == "model" ? ".gguf" : ".txt")
      }
      guard matches else { continue }
      var current = hit
      for _ in 0..<5 {
        let role = attribute(current, kAXRoleAttribute) as? String
        if role == kAXRowRole,
           AXUIElementSetAttributeValue(current, kAXSelectedAttribute as CFString,
                                         kCFBooleanTrue) == .success {
          return true
        }
        guard let parent = attribute(current, kAXParentAttribute),
              CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
        current = parent as! AXUIElement
      }
    }
  }
  return false
}

var needsFile = CommandLine.arguments[5] != "directory"
let deadline = Date().addingTimeInterval(10)
var appHits = 0
var serviceHits = 0
var buttonHits = 0
repeat {
  // The native app already checked the exact directory and sheet parent.
  // Apple exposes remote Open panels through AX hit-testing. Restrict file
  // and confirmation button queries to the verified fixture sheet.
  guard let bounds = frame(sheet), frame(parent) != nil else {
    // WindowServer can publish the sheet before it finishes appearing.
    Thread.sleep(forTimeInterval: 0.1)
    continue
  }
  if needsFile {
    needsFile = !selectFile(bounds)
    if !needsFile { print("PASS selected only the file named for this fixture") }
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
