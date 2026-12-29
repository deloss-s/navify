import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // The menu and the window are made in code, not in a .xib: compiling one
  // takes ibtool, which comes only with the full Xcode.
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }

  private let menu = MainMenu()

  override func applicationWillFinishLaunching(_ notification: Notification) {
    NSApp.mainMenu = menu.bar
    NSApp.windowsMenu = menu.windowMenu
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    let window = MainFlutterWindow(menu: menu)
    mainFlutterWindow = window
    window.makeKeyAndOrderFront(nil)
    super.applicationDidFinishLaunching(notification)
  }

  // Closing the window hides it, and the music goes on.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag { mainFlutterWindow?.makeKeyAndOrderFront(nil) }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
