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
      // An external tab belongs to the user. Only discard the local callback.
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
    channel.setMethodCallHandler(nil)
    callback = nil
  }
}
