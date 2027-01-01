// Compile with the same foreground owner, URL policy and Rust archive as
// Runner. No UIKit mocks or Apple emulation are involved in this test.
import Foundation

@main
@MainActor
struct ForegroundTest {
  typealias Reply = Result<Data?, HarnessFailure>
  static let sync = HarnessAction.exchange(Data([8, 3]))
  static let stop = HarnessAction.exchange(Data([8, 3, 18, 1, 115, 24, 12]))

  static func call(_ bridge: ForegroundHarness, _ action: HarnessAction) async -> Reply {
    await withCheckedContinuation { result in
      bridge.submit(action) { result.resume(returning: $0) }
    }
  }

  static func assertError(_ result: Reply, _ expected: HarnessFailure) {
    if case .failure(let failure) = result, failure == expected { return }
    fatalError("unexpected bridge result")
  }

  static func checkSignInURL() {
    let challenge = String(repeating: "Q", count: 43)
    let valid =
      "https://unit.supabase.co/auth/v1/authorize?provider=github&redirect_to="
      + "http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback&code_challenge=\(challenge)&code_challenge_method=s256"
    precondition(GitHubURL.authorization(valid) != nil)
    let mobile = valid.replacingOccurrences(
      of: "http%3A%2F%2F127.0.0.1%3A53682", with: "dev.looopmax.onagents%3A%2F%2Fauth")
      .replacingOccurrences(of: "%2Fauth%2Fcallback", with: "%2Fcallback")
    precondition(GitHubURL.authorization(mobile, mobile: true) != nil)
    precondition(GitHubURL.authorization(valid, mobile: true) == nil)
    precondition(GitHubURL.authorization(mobile) == nil)
    let redirect = GitHubURL.appRedirect
    precondition(GitHubURL.validCallback(URL(string: redirect + "?code=test")!))
    precondition(GitHubURL.validCallback(URL(string: redirect + "?error=access_denied")!))
    for invalid in ["?code=", "?code=x&code=y", "?code=x&error=y", "?code=x#token",
                    "/extra?code=x", "?access_token=x"] {
      precondition(!GitHubURL.validCallback(URL(string: redirect + invalid)!))
    }
    for url in [
      valid + "&provider=github", valid + "#token",
      valid.replacingOccurrences(of: "https:", with: "http:"),
      valid.replacingOccurrences(of: "unit.", with: "someone@unit."),
      valid.replacingOccurrences(of: "github", with: "email"),
      valid.replacingOccurrences(of: "53682", with: "53683"),
      valid.replacingOccurrences(of: "authorize", with: "logout"),
      valid.replacingOccurrences(of: challenge, with: "short"),
    ] {
      precondition(GitHubURL.authorization(url) == nil)
    }
  }

  static func main() async throws {
    checkSignInURL()
    let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    var samples = 0
    let bridge = ForegroundHarness(systemName: {
      samples += 1
      return "测试设备"
    }) { home }
    assertError(await call(bridge, sync), .inactive)
    bridge.enter()
    bridge.enter()
    assertError(await call(bridge, .exchange(Data())), .invalid)
    assertError(await call(bridge, .exchange(Data(count: 65537))), .invalid)
    guard let first = try await call(bridge, sync).get() else { fatalError() }
    precondition(first.count > 4 && first.starts(with: [8, 3]))

    // Leave and re-enter before dispatching a pending result to main.
    let stale: Reply = await withCheckedContinuation { result in
      bridge.submit(sync) { result.resume(returning: $0) }
      bridge.leave()
      bridge.enter()
    }
    assertError(stale, .inactive)
    let second = try await call(bridge, sync).get()
    precondition(second == first)
    let stopped = try await call(bridge, stop).get()
    precondition(stopped == Data([8, 3, 32, 1]))
    await withCheckedContinuation { result in
      bridge.leave { result.resume() }
    }
    assertError(await call(bridge, sync), .inactive)
    bridge.enter()
    assertError(await call(bridge, sync), .stopped)
    let restarted = try await call(bridge, .restart).get()
    precondition(restarted == nil)
    let restored = try await call(bridge, sync).get()
    precondition(restored == first)
    precondition(samples == 4) // Three foreground sessions plus explicit restart.
    await withCheckedContinuation { result in
      bridge.leave { result.resume() }
    }
    print(
      "PASS  iOS Runner queue, suspension, stale response, sticky stop, recovery and GitHub URL policy"
    )
  }
}
