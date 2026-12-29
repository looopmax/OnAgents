import XCTest

@testable import OnAgents

final class RunnerTests: XCTestCase {
  func testBrowserLinkIsBoundToTheGitHubFlow() throws {
    let challenge = String(repeating: "A", count: 43)
    let valid = "https://test.invalid/auth/v1/authorize?provider=github"
      + "&redirect_to=http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback"
      + "&code_challenge_method=s256&code_challenge=\(challenge)"
    XCTAssertNotNil(GitHubURL.authorization(valid))
    XCTAssertNil(GitHubURL.authorization(valid.replacingOccurrences(of: "github", with: "email")))
    XCTAssertNil(GitHubURL.authorization(valid.replacingOccurrences(of: "53682", with: "3000")))
    XCTAssertNil(GitHubURL.authorization(valid + "&extra=1"))
    XCTAssertNil(GitHubURL.authorization("file:///private/"))
  }
}
