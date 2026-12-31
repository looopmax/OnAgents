import Cocoa
import FlutterMacOS

final class UpdateChannel {
  private static let maxJobBytes: UInt64 = 65_536
  private static var suppressAutoExitInstall = false
  private var channel: FlutterMethodChannel?

  init(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/update.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
    self.channel = channel
  }

  func dispose() {
    channel?.setMethodCallHandler(nil)
    channel = nil
  }

  private static func expectedHelperPath() -> String? {
    return Bundle.main.executableURL?
      .deletingLastPathComponent()
      .appendingPathComponent("onagents-updater")
      .standardizedFileURL.path
  }

  private static func hasControlCharacters(_ value: String) -> Bool {
    return value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
  }

  private static func canonicalJobPath(_ path: String) -> String? {
    guard path.hasPrefix("/"), !hasControlCharacters(path) else { return nil }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
      !isDirectory.boolValue
    else { return nil }
    let canonicalJob = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    let canonicalHome = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    guard canonicalJob.hasPrefix(canonicalHome + "/") else { return nil }
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: canonicalJob),
      let size = (attrs[.size] as? NSNumber)?.uint64Value,
      size > 0, size <= maxJobBytes
    else { return nil }
    return canonicalJob
  }

  private static func spawnHelper(helperPath: String, jobPath: String) -> Bool {
    guard let canonicalJob = canonicalJobPath(jobPath) else { return false }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: helperPath)
    process.arguments = ["--job", canonicalJob]
    do {
      try process.run()
      return true
    } catch {
      return false
    }
  }

  static func launchReadyInstallOnExit() {
    if suppressAutoExitInstall { return }
    let readyURL = URL(fileURLWithPath: NSHomeDirectory())
      .appendingPathComponent("Library/Application Support/OnAgents/updates/ready-install.json")
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: readyURL.path),
      let size = (attrs[.size] as? NSNumber)?.uint64Value,
      size > 0, size <= maxJobBytes,
      let data = try? Data(contentsOf: readyURL, options: [.mappedIfSafe]),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return }
    guard let rawJob = object["jobPath"] as? String else { return }
    let helperPath: String
    if let rawHelper = object["helperPath"] as? String {
      guard let expected = expectedHelperPath(),
        URL(fileURLWithPath: rawHelper).standardizedFileURL.path
          == URL(fileURLWithPath: expected).standardizedFileURL.path
      else { return }
      helperPath = expected
    } else {
      guard let expected = expectedHelperPath() else { return }
      helperPath = expected
    }
    guard FileManager.default.isExecutableFile(atPath: helperPath) else { return }
    _ = spawnHelper(helperPath: helperPath, jobPath: rawJob)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "info":
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        ?? "0.0.0"
      let buildRaw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
      let build = Int(buildRaw) ?? 0
      let bundleReceipt = Bundle.main.bundleURL
        .appendingPathComponent("Contents/_MASReceipt/receipt").path
      let receiptURL = Bundle.main.appStoreReceiptURL
      let hasReceipt = FileManager.default.fileExists(atPath: bundleReceipt)
        || (receiptURL?.lastPathComponent == "receipt"
          && FileManager.default.fileExists(atPath: receiptURL?.path ?? ""))
      result([
        "version": version,
        "build": build,
        "installKind": hasReceipt ? "mas" : "macDirect",
        "supportedAbis": [String](),
        "certificateSha256": NSNull(),
      ])
    case "openExternalUrl":
      guard let raw = call.arguments as? String, !Self.hasControlCharacters(raw),
        let components = URLComponents(string: raw),
        components.scheme == "https",
        let host = components.host, !host.isEmpty,
        let url = components.url
      else {
        result(false)
        return
      }
      result(NSWorkspace.shared.open(url))
    case "openPath":
      guard let path = call.arguments as? String, !path.isEmpty,
        !Self.hasControlCharacters(path),
        FileManager.default.fileExists(atPath: path)
      else {
        result(false)
        return
      }
      NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
      result(true)
    case "launchHelperAndExit":
      guard let values = call.arguments as? [String: Any],
        let rawHelper = values["helperPath"] as? String,
        let rawJob = values["jobPath"] as? String,
        let expectedHelper = Self.expectedHelperPath(),
        URL(fileURLWithPath: rawHelper).standardizedFileURL.path
          == URL(fileURLWithPath: expectedHelper).standardizedFileURL.path,
        let canonicalJob = Self.canonicalJobPath(rawJob)
      else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      let helperPath = URL(fileURLWithPath: expectedHelper).path
      do {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: helperPath)
        process.arguments = ["--job", canonicalJob]
        try process.run()
      } catch {
        result(FlutterError(code: "spawn", message: nil, details: nil))
        return
      }
      Self.suppressAutoExitInstall = true
      result(nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        NSApp.terminate(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
