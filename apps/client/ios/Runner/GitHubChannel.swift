import AuthenticationServices
import CryptoKit
import Flutter
import UIKit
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
final class GitHubChannel: NSObject {
  private weak var host: FlutterViewController?
  private var appleLogin: AppleLogin?
  private let channel: FlutterMethodChannel
  private let storage = DispatchQueue(label: "dev.looopmax.onagents.login")
  private let session = SessionKeychain(service: "dev.looopmax.onagents.github.v1")

  private let pending = SessionKeychain(service: "dev.looopmax.onagents.github.pending.v1")
  private var callback: String?

  func receive(_ url: URL, notify: Bool = true) {
    guard GitHubURL.validCallback(url), callback == nil else { return }
    callback = url.absoluteString
    if notify { channel.invokeMethod("callbackReady", arguments: nil) }
  }

  private func keychain(_ name: String?) -> SessionKeychain? {
    switch name {
    case "session": return session
    case "pending": return pending
    default: return nil
    }
  }

  init(_ controller: FlutterViewController) {
    host = controller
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
    case "signInApple":
      guard let nonce = call.arguments as? String, (1...1024).contains(nonce.utf8.count)
      else { return result(invalid) }
      guard appleLogin == nil, let window = host?.viewIfLoaded?.window else {
        return result(FlutterError(code: "inactive", message: nil, details: nil))
      }
      let login = AppleLogin(window: window) { [weak self] value in
        self?.appleLogin = nil
        result(value)
      }
      appleLogin = login
      login.start(nonce: nonce)
    case "open":
      guard let raw = call.arguments as? String,
        let url = GitHubURL.authorization(raw, mobile: true)
      else { return result(invalid) }
      // The browser must outlive this process during GitHub 2FA or app switching.
      callback = nil
      UIApplication.shared.open(url) { opened in
        if opened { result(nil) }
        else { result(FlutterError(code: "browser", message: nil, details: nil)) }
      }
    case "closeBrowser":
      // Cancel our native sheet, leaving any external browser tab untouched.
      appleLogin?.cancel()
      callback = nil
      result(nil)
    case "takeCallback":
      let value = callback
      callback = nil
      result(value)
    case "read":
      guard let store = keychain(call.arguments as? String) else { return result(invalid) }
      credential(result, store) { try $0.read() }
    case "save":
      guard let values = call.arguments as? [String: Any],
        let store = keychain(values["name"] as? String),
        let raw = values["value"], raw is NSNull || raw is String
      else {
        return result(invalid)
      }
      let text = raw as? String
      credential(result, store) {
        try $0.save(text)
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func credential(
    _ result: @escaping FlutterResult, _ store: SessionKeychain,
    _ work: @escaping @Sendable (SessionKeychain) throws -> String?
  ) {
    storage.async {
      do {
        let value = try work(store)
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "storage", message: nil, details: nil))
        }
      }
    }
  }

  func detach() {
    appleLogin?.cancel()
    channel.setMethodCallHandler(nil)
    callback = nil
  }
}

@MainActor
private final class AppleLogin: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding {
  private let window: UIWindow
  private var controller: ASAuthorizationController?
  private var reply: FlutterResult?

  init(window: UIWindow, reply: @escaping FlutterResult) {
    self.window = window
    self.reply = reply
    super.init()
  }

  func start(nonce: String) {
    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = [.email]
    request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    let controller = ASAuthorizationController(authorizationRequests: [request])
    controller.delegate = self
    controller.presentationContextProvider = self
    self.controller = controller
    controller.performRequests()
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    window
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let data = credential.identityToken, let token = String(data: data, encoding: .utf8),
      !token.isEmpty
    else { return finish(FlutterError(code: "apple", message: nil, details: nil)) }
    finish(token)
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    let cancelled = (error as? ASAuthorizationError)?.code == .canceled
    finish(FlutterError(code: cancelled ? "cancelled" : "apple", message: nil, details: nil))
  }

  func cancel() {
    controller?.delegate = nil
    if #available(iOS 16.0, *) { controller?.cancel() }
    finish(FlutterError(code: "cancelled", message: nil, details: nil))
  }

  private func finish(_ value: Any) {
    let complete = reply
    reply = nil
    controller = nil
    complete?(value)
  }
}
