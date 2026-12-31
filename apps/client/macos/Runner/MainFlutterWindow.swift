import Cocoa
import Darwin
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Launch Services normally reopens the running app. Also cover concurrent
  // direct launches of the binary before either app has a Flutter engine.
  private static var instanceLock: FileHandle?
  private var github: FlutterMethodChannel?
  private var scopedTools: FlutterMethodChannel?

  private func registerScopedTools(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/scoped-tools.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "directoryBookmark" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String, !path.isEmpty else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      do {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let bookmark = try directory.bookmarkData(
          options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        result(FlutterStandardTypedData(bytes: bookmark))
      } catch {
        result(FlutterError(code: "bookmark", message: nil, details: nil))
      }
    }
    scopedTools = channel
  }

  // The desktop account worker and client still coordinate the session
  // through the same private, locked file. Only the public URL goes to Cocoa.
  private func registerGitHub(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/github.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "activate" {
        guard let self, call.arguments == nil else {
          result(FlutterError(code: "invalid", message: nil, details: nil))
          return
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        self.restoreMainWindow()
        if #available(macOS 14.0, *) {
          _ = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
        } else {
          NSApp.activate(ignoringOtherApps: true)
        }
        result(nil)
        return
      }
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let raw = call.arguments as? String, let url = GitHubURL.authorization(raw) else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      guard NSWorkspace.shared.open(url) else {
        result(FlutterError(code: "browser", message: nil, details: nil))
        return
      }
      result(nil)
    }
    github = channel
  }

  private static func claimInstance() throws -> Bool {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let path = support.appendingPathComponent("dev.looopmax.onagents.client.lock")
    let fd = open(path.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      let code = errno
      Darwin.close(fd)
      if code == EWOULDBLOCK { return false }
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }
    instanceLock = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    return true
  }

  override func awakeFromNib() {
    do {
      guard try Self.claimInstance() else {
        if let id = Bundle.main.bundleIdentifier {
          let primary = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
          primary?.activate(options: [.activateAllWindows])
        }
        exit(EXIT_SUCCESS)
      }
    } catch {
      NSAlert(error: error).runModal()
      exit(EXIT_FAILURE)
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerGitHub(flutterViewController.engine.binaryMessenger)
    registerScopedTools(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
