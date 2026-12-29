import Cocoa

/// The menu bar. Items of the app itself are sent to Dart by name.
class MainMenu: NSObject, NSMenuItemValidation {
  let bar = NSMenu()
  private(set) var windowMenu = NSMenu()

  var onCommand: ((String) -> Void)?
  var signedIn = false
  var typing = false

  /// Shortcuts that move the cursor while the user types.
  private static let cursorCommands: Set<String> = ["next", "previous", "volumeUp", "volumeDown"]

  override init() {
    super.init()
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""

    add(name, [
      item("About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
      .separator(),
      command("Settings…", "settings", ","),
      .separator(),
      item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"),
      item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
      item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
      .separator(),
      item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"),
    ])
    add("Edit", [
      item("Undo", Selector(("undo:")), "z"),
      item("Redo", Selector(("redo:")), "z", [.command, .shift]),
      .separator(),
      item("Cut", #selector(NSText.cut(_:)), "x"),
      item("Copy", #selector(NSText.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste(_:)), "v"),
      item("Select All", #selector(NSText.selectAll(_:)), "a"),
      .separator(),
      command("Search", "search", "k"),
    ])
    add("View", [
      command("Refresh", "refresh", "r"),
      .separator(),
      item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])
    func arrow(_ key: Int) -> String { String(UnicodeScalar(key)!) }
    add("Playback", [
      // Space works too, but as a menu shortcut it would break typing.
      command("Play or Pause", "playPause", "p"),
      command("Next", "next", arrow(NSRightArrowFunctionKey)),
      command("Previous", "previous", arrow(NSLeftArrowFunctionKey)),
      .separator(),
      command("Volume Up", "volumeUp", arrow(NSUpArrowFunctionKey)),
      command("Volume Down", "volumeDown", arrow(NSDownArrowFunctionKey)),
      .separator(),
      command("Like or Unlike", "like", "l"),
    ])
    windowMenu = add("Window", [
      item("Close", #selector(NSWindow.performClose(_:)), "w"),
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
      item("Zoom", #selector(NSWindow.performZoom(_:))),
      .separator(),
      item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
    ])
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let name = item.representedObject as? String else { return true }
    return signedIn && !(typing && MainMenu.cursorCommands.contains(name))
  }

  @objc private func send(_ sender: NSMenuItem) {
    // Settings and search are useless in a closed window.
    if let name = sender.representedObject as? String {
      if name == "settings" || name == "search" {
        (NSApp.delegate as? AppDelegate)?.mainFlutterWindow?.makeKeyAndOrderFront(nil)
      }
      onCommand?(name)
    }
  }

  @discardableResult
  private func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
    let menu = NSMenu(title: title)
    menu.items = items
    let holder = NSMenuItem()
    holder.submenu = menu
    bar.addItem(holder)
    return menu
  }

  private func item(
    _ title: String, _ action: Selector, _ key: String = "",
    _ modifiers: NSEvent.ModifierFlags = .command
  ) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    return item
  }

  private func command(_ title: String, _ name: String, _ key: String) -> NSMenuItem {
    let item = item(title, #selector(send(_:)), key)
    item.target = self
    item.representedObject = name
    return item
  }
}
