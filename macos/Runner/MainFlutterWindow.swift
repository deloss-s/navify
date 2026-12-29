import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private let services: PlatformChannel

  init(menu: MainMenu) {
    let controller = FlutterViewController()
    services = PlatformChannel(messenger: controller.engine.binaryMessenger, menu: menu)
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    title = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""
    // The app draws its own top bar behind the system's buttons.
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    // An empty toolbar makes the title bar taller, which centers the buttons.
    toolbar = NSToolbar()
    toolbarStyle = .unified
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = NSColor(red: 0.055, green: 0.059, blue: 0.071, alpha: 1)

    contentViewController = controller
    // Setting the controller shrinks the window to its empty view.
    setContentSize(NSSize(width: 1280, height: 800))
    contentMinSize = NSSize(width: 900, height: 600)
    center()
    setFrameAutosaveName("Main")
    delegate = self
    services.window = self

    RegisterGeneratedPlugins(registry: controller)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if styleMask.contains(.fullScreen) {
      toggleFullScreen(nil)
    } else {
      orderOut(nil)
    }
    return false
  }

  // In full screen the toolbar would become a grey strip over the content.
  func windowWillEnterFullScreen(_ notification: Notification) { toolbar = nil }
  func windowDidExitFullScreen(_ notification: Notification) { toolbar = NSToolbar() }
}
