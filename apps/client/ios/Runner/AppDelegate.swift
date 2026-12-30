import Flutter
import UIKit

private func workspaceDirectory() throws -> URL {
  let files = FileManager.default
  var url = try files.url(
    for: .applicationSupportDirectory, in: .userDomainMask,
    appropriateFor: nil, create: true
  )
  .appendingPathComponent("OnAgents", isDirectory: true)
  try files.createDirectory(at: url, withIntermediateDirectories: true)
  let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
  guard info.isDirectory == true, info.isSymbolicLink != true else { throw HarnessFailure.storage }
  try files.setAttributes(
    [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
    ofItemAtPath: url.path)
  var attributes = URLResourceValues()
  attributes.isExcludedFromBackup = true
  try url.setResourceValues(attributes)
  return url
}

@MainActor
private final class Suspension {
  private var task = UIBackgroundTaskIdentifier.invalid

  init() {
    task = UIApplication.shared.beginBackgroundTask(withName: "Close workspace") { [weak self] in
      self?.finish()
    }
  }

  func finish() {
    guard task != .invalid else { return }
    let active = task
    task = .invalid
    UIApplication.shared.endBackgroundTask(active)
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

// Flutter's SafeArea uses the rectangular view insets. On a windowed iPad
// the system controls can instead occupy just the top-left corner. Request
// the vertical layout region on the window so the new inset cannot feed
// back into its own calculation, or hide the first navigation button.
@objc(OnAgentsViewController)
final class OnAgentsViewController: FlutterViewController {
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    #if compiler(>=6.2)
      if #available(iOS 26.0, *), let window = view.window,
        traitCollection.userInterfaceIdiom == .pad
      {
        let region = window.layoutGuide(for: .safeArea(cornerAdaptation: .vertical))
        let extra = max(0, region.layoutFrame.minY - window.safeAreaInsets.top)
        if additionalSafeAreaInsets.top != extra {
          additionalSafeAreaInsets.top = extra
        }
      }
    #endif
  }
}

// Only one application scene is enabled. A disconnect from an old scene
// must never close the new scene's writer, even on a rapid reconnection.
@MainActor
final class SceneDelegate: FlutterSceneDelegate {
  private static let harness = ForegroundHarness(systemName: { UIDevice.current.name }) { try workspaceDirectory() }
  private static weak var owner: SceneDelegate?
  private var channel: FlutterMethodChannel?
  private var github: GitHubChannel?

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let root = window?.rootViewController as? FlutterViewController else { return }
    github = GitHubChannel(root)
    if UIApplication.shared.applicationState != .background { activate() }
    channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/harness.v1", binaryMessenger: root.binaryMessenger)
    channel?.setMethodCallHandler { [weak self] call, reply in
      guard let self = self, self === SceneDelegate.owner else {
        return reply(FlutterError(code: "inactive", message: nil, details: nil))
      }
      let action: HarnessAction
      switch call.method {
      case "start" where call.arguments == nil:
        action = .restart
      case "exchange":
        guard let bytes = call.arguments as? FlutterStandardTypedData else {
          return reply(FlutterError(code: "invalid", message: nil, details: nil))
        }
        action = .exchange(bytes.data)
      case "start":
        return reply(FlutterError(code: "invalid", message: nil, details: nil))
      default:
        return reply(FlutterMethodNotImplemented)
      }
      SceneDelegate.harness.submit(action) { result in
        switch result {
        case .success(let bytes): reply(bytes.map { FlutterStandardTypedData(bytes: $0) })
        case .failure(let status):
          reply(FlutterError(code: status.rawValue, message: nil, details: nil))
        }
      }
    }
  }

  private func activate() {
    if Self.owner !== self {
      if Self.owner != nil { Self.harness.leave() }
      Self.owner = self
    }
    Self.harness.enter()
  }

  private func retire() {
    guard Self.owner === self else { return }
    Self.owner = nil
    let suspension = Suspension()
    Self.harness.leave { suspension.finish() }
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    activate()
    super.sceneWillEnterForeground(scene)
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    retire()
    super.sceneDidEnterBackground(scene)
  }

  override func sceneDidDisconnect(_ scene: UIScene) {
    channel?.setMethodCallHandler(nil)
    channel = nil
    github?.detach()
    github = nil
    retire()
    super.sceneDidDisconnect(scene)
  }
}
