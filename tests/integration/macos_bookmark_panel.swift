// Smoke-test app launched only by tool/check_macos_bookmark.py.
// The child starts before selection, so it cannot inherit the panel's new grant.
import AppKit
import Foundation

func emit(_ values: [String: Any]) {
  guard let data = try? JSONSerialization.data(withJSONObject: values) else { exit(2) }
  FileHandle.standardOutput.write(data + Data([10]))
}

@MainActor
final class Probe: NSObject, NSApplicationDelegate, NSOpenSavePanelDelegate {
  let directory: URL
  let token: String
  let fileOnly = CommandLine.arguments[3] != "directory"
  var fileName: String { "A-" + token + (CommandLine.arguments[3] == "model" ? ".gguf" : ".txt") }
  var child: Process?
  var activePanel: NSOpenPanel?
  var parentWindow: NSWindow?

  init(directory: URL, token: String) {
    self.directory = directory
    self.token = token
  }

  func isFixture(_ url: URL?) -> Bool {
    guard let path = url?.path else { return false }
    return path == directory.path || "/private" + path == directory.path
  }

  func isSelection(_ url: URL) -> Bool {
    if !fileOnly { return isFixture(url) }
    return isFixture(url.deletingLastPathComponent()) && url.lastPathComponent == fileName
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    emit(["event": "ready", "home": NSHomeDirectory(), "id": Bundle.main.bundleIdentifier ?? "",
          "locked": (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true])
    DispatchQueue.global().async {
      while let op = readLine() {
        DispatchQueue.main.async { self.performCommand(op) }
      }
      DispatchQueue.main.async { NSApp.terminate(nil) }
    }
  }

  func performCommand(_ op: String) {
    do {
      switch op {
      case "start":
        guard child == nil, let contents = Bundle.main.executableURL?.deletingLastPathComponent()
          .deletingLastPathComponent() else { exit(3) }
        let p = Process()
        p.executableURL = contents.appendingPathComponent("Helpers/BookmarkHost")
        p.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory(),
                         "NO_PROXY": "127.0.0.1,localhost,::1", "no_proxy": "127.0.0.1,localhost,::1"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.standardError
        try p.run()
        child = p
        emit(["event": "host", "pid": p.processIdentifier])
      case "restart":
        guard let old = child, old.isRunning else { exit(4) }
        old.terminate()
        old.waitUntilExit()
        child = nil
        performCommand("start")
      case "panel":
        guard child?.isRunning == true, activePanel == nil else { exit(4) }
        NSApp.setActivationPolicy(.regular)
        let panel = NSOpenPanel()
        panel.title = "OnAgents directory grant " + token
        panel.message = fileOnly ? "Select " + fileName : "Select the synthetic folder " + directory.lastPathComponent
        panel.prompt = "Approve fixture " + token
        panel.canChooseDirectories = !fileOnly
        panel.canChooseFiles = fileOnly
        panel.resolvesAliases = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        panel.delegate = self
        activePanel = panel
        NSApp.activate(ignoringOtherApps: true)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 180),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "OnAgents isolated bookmark " + token
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.makeKeyAndOrderFront(nil)
        parentWindow = window
        panel.beginSheetModal(for: window) { result in
          defer { self.activePanel = nil }
          guard result == .OK, let url = panel.url, self.isSelection(url) else {
            emit(["event": "cancelled"])
            return
          }
          do {
            // Match Runner's URL reconstruction from the Flutter file-selector path.
            let selected = URL(fileURLWithPath: url.path, isDirectory: !self.fileOnly)
            let data = try selected.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            emit(["event": "bookmark", "path": url.path, "data": data.base64EncodedString()])
          } catch {
            emit(["event": "failed-bookmark"])
          }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
          panel.makeKeyAndOrderFront(nil)
          emit(["event": "panel", "visible": panel.isVisible, "window": panel.windowNumber,
                "parent": window.windowNumber, "sheet": panel.sheetParent === window, "key": panel.isKeyWindow,
                "target": self.isFixture(panel.directoryURL), "currentLeaf": panel.directoryURL?.lastPathComponent == self.directory.lastPathComponent,
                "active": NSApp.isActive, "locked": (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true])
        }
      case "quit":
        activePanel?.cancel(nil)
        NSApp.terminate(nil)
      default:
        exit(5)
      }
    } catch {
      emit(["event": "launch-error"])
    }
  }

  func panel(_ sender: Any, validate url: URL) throws {
    if !isSelection(url) {
      throw NSError(domain: "local.onagents.bookmark-test", code: 1)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    if let child, child.isRunning {
      child.terminate()
      child.waitUntilExit()
    }
  }
}

guard CommandLine.arguments.count == 4, ["file", "model", "directory"].contains(CommandLine.arguments[3]) else { exit(1) }
let path = CommandLine.arguments[1]
let token = CommandLine.arguments[2]
guard token.range(of: "^[a-f0-9]{16}$", options: .regularExpression) != nil,
      path.hasPrefix("/private/tmp/oa-bookmark-"),
      URL(fileURLWithPath: path).lastPathComponent == "Selected-" + token,
      Bundle.main.bundleIdentifier == "local.onagents.bookmark" + token else { exit(1) }
MainActor.assumeIsolated {
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  let delegate = Probe(directory: URL(fileURLWithPath: path, isDirectory: true), token: token)
  app.delegate = delegate
  withExtendedLifetime(delegate) { app.run() }
}
