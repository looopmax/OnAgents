import AuthenticationServices
import Cocoa
import CryptoKit
import Security
import Darwin
import FlutterMacOS
@preconcurrency import UserNotifications

class MainFlutterWindow: NSWindow {
  // Launch Services normally reopens the running app. Also cover concurrent
  // direct launches of the binary before either app has a Flutter engine.
  private static var instanceLock: FileHandle?
  private var github: FlutterMethodChannel?
  private var appleController: ASAuthorizationController?
  private var appleResult: FlutterResult?
  private var notifications: SystemNotificationBridge?
  private var scopedTools: FlutterMethodChannel?
  private var updates: UpdateChannel?

  deinit {
    updates?.dispose()
  }

  private func registerScopedTools(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/scoped-tools.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let isDirectory = call.method == "directoryBookmark"
      guard isDirectory || call.method == "fileBookmark" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String, !path.isEmpty else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      do {
        let selected = URL(fileURLWithPath: path, isDirectory: isDirectory)
        let bookmark = try selected.bookmarkData(
          options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        result(FlutterStandardTypedData(bytes: bookmark))
      } catch {
        result(FlutterError(code: "bookmark", message: nil, details: nil))
      }
    }
    scopedTools = channel
  }

  // The desktop account worker and client still coordinate the session
  // through the same private, locked file. Apple returns its token to Dart only.
  private func registerGitHub(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/github.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "signInApple" {
        guard let self, let nonce = call.arguments as? String,
          (1...1024).contains(nonce.utf8.count)
        else { return result(FlutterError(code: "invalid", message: nil, details: nil)) }
        self.startApple(nonce: nonce, result: result)
        return
      }
      if call.method == "cancelApple" {
        if let self, let controller = self.appleController {
          controller.delegate = nil
          if #available(macOS 13.0, *) { controller.cancel() }
          self.finishApple(controller, FlutterError(code: "cancelled", message: nil, details: nil))
        }
        result(nil)
        return
      }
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
    var windowFrame = self.frame
    if let visible = (screen ?? NSScreen.main)?.visibleFrame {
      let width = min(1280, visible.width)
      let height = min(820, visible.height)
      windowFrame = NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                           width: width, height: height)
    }
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerGitHub(flutterViewController.engine.binaryMessenger)
    notifications = SystemNotificationBridge(messenger: flutterViewController.engine.binaryMessenger)
    registerScopedTools(flutterViewController.engine.binaryMessenger)
    updates = UpdateChannel(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

extension MainFlutterWindow: ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding {
  private func startApple(nonce: String, result: @escaping FlutterResult) {
    guard let task = SecTaskCreateFromSelf(nil),
      let modes = SecTaskCopyValueForEntitlement(
        task, "com.apple.developer.applesignin" as CFString, nil) as? [String],
      modes.contains("Default")
    else { return result(FlutterError(code: "missing_entitlement", message: nil, details: nil)) }
    guard appleController == nil, isVisible else {
      return result(FlutterError(code: "inactive", message: nil, details: nil))
    }
    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = [.email]
    request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    let controller = ASAuthorizationController(authorizationRequests: [request])
    controller.delegate = self
    controller.presentationContextProvider = self
    appleController = controller
    appleResult = result
    controller.performRequests()
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    self
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let data = credential.identityToken, let token = String(data: data, encoding: .utf8),
      !token.isEmpty
    else { return finishApple(controller, FlutterError(code: "apple", message: nil, details: nil)) }
    finishApple(controller, token)
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    let cancelled = (error as? ASAuthorizationError)?.code == .canceled
    finishApple(controller, FlutterError(code: cancelled ? "cancelled" : "apple", message: nil, details: nil))
  }

  private func finishApple(_ controller: ASAuthorizationController, _ value: Any) {
    guard appleController === controller else { return }
    let complete = appleResult
    appleResult = nil
    appleController = nil
    complete?(value)
  }
}

@MainActor
private final class SystemNotificationBridge: NSObject, UNUserNotificationCenterDelegate {
  private static let enabledKey = "systemNotifications.enabled"
  private static let mutedKey = "systemNotifications.mutedThreads"
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    center.delegate = self
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/notifications.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else {
        reply(FlutterError(code: "inactive", message: nil, details: nil))
        return
      }
      switch call.method {
      case "state": self.readState(reply)
      case "requestPermission": self.requestPermission(reply)
      case "setEnabled":
        guard let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool else {
          reply(FlutterError(code: "invalid", message: "enabled is required", details: nil))
          return
        }
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if !enabled { self.removeAll() }
        self.readState(reply)
      case "setMuted":
        guard let values = call.arguments as? [String: Any],
          let thread = values["threadId"] as? String, !thread.isEmpty,
          let muted = values["muted"] as? Bool
        else {
          reply(FlutterError(code: "invalid", message: "threadId and muted are required", details: nil))
          return
        }
        var threads = Set(UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [])
        if muted { threads.insert(thread) } else { threads.remove(thread) }
        UserDefaults.standard.set(threads.sorted(), forKey: Self.mutedKey)
        if muted { self.remove(thread: thread) }
        self.readState(reply)
      case "showUnread":
        guard let values = call.arguments as? [String: Any],
          let thread = values["threadId"] as? String, !thread.isEmpty,
          let tail = values["tail"] as? Int, tail > 0
        else {
          reply(FlutterError(code: "invalid", message: "threadId and tail are required", details: nil))
          return
        }
        self.showUnread(thread: thread, tail: tail)
        reply(nil)
      case "openSettings":
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        guard let url, NSWorkspace.shared.open(url) else {
          reply(FlutterError(code: "settings", message: "Unable to open Notification Settings", details: nil))
          return
        }
        reply(nil)
      default: reply(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  private func readState(_ reply: @escaping FlutterResult) {
    center.getNotificationSettings { settings in
      Task { @MainActor in
        let authorization: String
        switch settings.authorizationStatus {
        case .notDetermined: authorization = "notDetermined"
        case .denied: authorization = "denied"
        case .authorized, .provisional: authorization = "allowed"
        @unknown default: authorization = "denied"
        }
        reply([
          "authorization": authorization,
          "enabled": UserDefaults.standard.bool(forKey: Self.enabledKey),
          "mutedThreads": UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [],
        ])
      }
    }
  }

  private func requestPermission(_ reply: @escaping FlutterResult) {
    center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
      Task { @MainActor [weak self] in self?.readState(reply) }
    }
  }

  private func showUnread(thread: String, tail: Int) {
    guard UserDefaults.standard.bool(forKey: Self.enabledKey),
      !(UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? []).contains(thread)
    else { return }
    center.getNotificationSettings { [weak self] settings in
      guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
      else { return }
      Task { @MainActor [weak self] in
        guard let self else { return }
        let content = UNMutableNotificationContent()
        content.title = "有新的群消息"
        content.body = "打开 OnAgents 查看未读消息"
        content.sound = .default
        content.userInfo = ["threadId": thread, "tail": tail]
        let request = UNNotificationRequest(
          identifier: "onagents.group.\(thread)", content: content, trigger: nil)
        try? await self.center.add(request)
      }
    }
  }

  private func remove(thread: String) {
    let identifier = "onagents.group.\(thread)"
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
  }

  private func removeAll() {
    center.getPendingNotificationRequests { [weak self] requests in
      let ids = requests.map(\.identifier).filter { $0.hasPrefix("onagents.group.") }
      Task { @MainActor [weak self] in
        self?.center.removePendingNotificationRequests(withIdentifiers: ids)
      }
    }
    center.getDeliveredNotifications { [weak self] requests in
      let ids = requests.map(\.request.identifier).filter { $0.hasPrefix("onagents.group.") }
      Task { @MainActor [weak self] in
        self?.center.removeDeliveredNotifications(withIdentifiers: ids)
      }
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
}
