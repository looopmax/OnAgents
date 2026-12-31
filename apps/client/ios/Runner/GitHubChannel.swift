import Flutter
import AuthenticationServices
import Security

struct SessionKeychain {
  let service: String

  private var item: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: "session",
      kSecAttrSynchronizable as String: false,
    ]
  }

  func read() throws -> String? {
    var query = item
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let bytes = result as? Data, bytes.count <= 65536,
      let text = String(data: bytes, encoding: .utf8)
    else { throw HarnessFailure.storage }
    return text
  }

  func save(_ value: String?) throws {
    guard let value = value else {
      let status = SecItemDelete(item as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw HarnessFailure.storage
      }
      return
    }
    guard !value.isEmpty, value.utf8.count <= 65536 else { throw HarnessFailure.invalid }
    let attributes: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(item as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      let newItem = item.merging(attributes) { _, new in new }
      status = SecItemAdd(newItem as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw HarnessFailure.storage }
  }
}

@MainActor
private final class LoginAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
  let window: UIWindow

  init(_ window: UIWindow) {
    self.window = window
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    window
  }
}

@MainActor
final class GitHubChannel: NSObject {
  private let channel: FlutterMethodChannel
  private weak var controller: FlutterViewController?
  private var browser: ASWebAuthenticationSession?
  // The system keeps only a weak reference to its presentation provider.
  private var anchor: LoginAnchor?
  private let storage = DispatchQueue(label: "dev.looopmax.onagents.login")
  private let session = SessionKeychain(service: "dev.looopmax.onagents.github.v1")

  init(_ controller: FlutterViewController) {
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/github.v1", binaryMessenger: controller.binaryMessenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        return result(FlutterError(code: "inactive", message: nil, details: nil))
      }
      self.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let invalid = FlutterError(code: "invalid", message: nil, details: nil)
    switch call.method {
    case "open":
      guard browser == nil, let host = controller, host.presentedViewController == nil,
        let window = host.viewIfLoaded?.window,
        let raw = call.arguments as? String, let url = GitHubURL.authorization(raw)
      else {
        return result(invalid)
      }
      // The existing Dart listener validates the fixed HTTP loopback redirect.
      // Never register a broad "http" scheme or intercept the authorization code.
      let context = LoginAnchor(window)
      let login = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) {
        [weak self, weak context] _, _ in
        Task { @MainActor in
          // A previous cancellation can finish after a new login has started.
          guard let self, let context, self.anchor === context else { return }
          self.browser = nil
          self.anchor = nil
          self.channel.invokeMethod("browserClosed", arguments: nil)
        }
      }
      login.presentationContextProvider = context
      login.prefersEphemeralWebBrowserSession = false
      anchor = context
      browser = login
      guard login.start() else {
        closeBrowser()
        return result(FlutterError(code: "browser", message: nil, details: nil))
      }
      result(nil)
    case "closeBrowser":
      closeBrowser()
      result(nil)
    case "read":
      guard (call.arguments as? String) == "session" else { return result(invalid) }
      credential(result) { try $0.read() }
    case "save":
      guard let values = call.arguments as? [String: Any],
        (values["name"] as? String) == "session",
        let raw = values["value"], raw is NSNull || raw is String
      else {
        return result(invalid)
      }
      let text = raw as? String
      credential(result) {
        try $0.save(text)
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func credential(
    _ result: @escaping FlutterResult,
    _ work: @escaping @Sendable (SessionKeychain) throws -> String?
  ) {
    storage.async { [session] in
      do {
        let value = try work(session)
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "storage", message: nil, details: nil))
        }
      }
    }
  }

  private func closeBrowser() {
    let current = browser
    browser = nil
    anchor = nil
    current?.cancel()
  }

  func detach() {
    channel.setMethodCallHandler(nil)
    closeBrowser()
  }
}
