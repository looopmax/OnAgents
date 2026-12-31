import Cocoa
import FlutterMacOS

// Compiled only into the temporary test bundle. No Accessibility permissions,
// global keystrokes, browser, or changes to any other app's windows.
func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {
  let channel = FlutterMethodChannel(
    name: "local.auth.probe",
    binaryMessenger: registry.registrar(forPlugin: "LocalAuthProbe").messenger)
  var original: NSWindow?
  channel.setMethodCallHandler { call, result in
    guard let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }) else {
      exit(11)
    }
    switch call.method {
    case "leave":
      original = window
      window.miniaturize(nil)
      NSApp.hide(nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        guard window.isMiniaturized, !NSApp.isActive else { exit(12) }
        result(nil)
      }
    case "verify":
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        let focused = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
        let report = "same=\(original === window) visible=\(window.isVisible) mini=\(window.isMiniaturized) key=\(window.isKeyWindow) active=\(NSApp.isActive) front=\(focused)"
        FileHandle.standardError.write(Data((report + "\n").utf8))
        guard original === window, NSApp.windows.filter({ $0 is MainFlutterWindow }).count == 1,
              window.isVisible, !window.isMiniaturized, window.isKeyWindow,
              NSApp.isActive, focused
        else { exit(13) }
        exit(0)
      }
    default:
      exit(14)
    }
  }
}
