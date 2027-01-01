import Foundation

enum GitHubURL {
  static let redirect = "http://127.0.0.1:53682/auth/callback"

  static let appScheme = "dev.looopmax.onagents"
  static let appRedirect = appScheme + "://auth/callback"

  static func validCallback(_ url: URL) -> Bool {
    guard url.absoluteString.utf8.count <= 8192,
      url.absoluteString.hasPrefix(appRedirect + "?"),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.fragment == nil, let items = parts.queryItems
    else { return false }
    let results = items.filter { $0.name == "code" || $0.name == "error" }
    return results.count == 1 && results[0].value?.isEmpty == false
  }

  // Dart builds this URL from the configured project. Do not turn the
  // native channel into a general-purpose URL or custom scheme launcher.
  static func authorization(_ value: String, mobile: Bool = false) -> URL? {
    guard value.utf8.count <= 8192,
      let parts = URLComponents(string: value),
      parts.scheme == "https", parts.host?.isEmpty == false,
      parts.user == nil, parts.password == nil, parts.fragment == nil,
      parts.percentEncodedPath == "/auth/v1/authorize",
      let items = parts.queryItems, items.count == 4
    else { return nil }
    let expected = [
      "provider": "github", "redirect_to": mobile ? appRedirect : redirect, "code_challenge_method": "s256",
    ]
    for (key, string) in expected {
      guard items.contains(where: { $0.name == key && $0.value == string }) else { return nil }
    }
    guard let challenge = items.first(where: { $0.name == "code_challenge" })?.value,
      challenge.utf8.count == 43,
      challenge.utf8.allSatisfy({ byte in
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
          || byte == 45 || byte == 95
      })
    else { return nil }
    return parts.url
  }
}
