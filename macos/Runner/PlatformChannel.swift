import Cocoa
import FlutterMacOS

/// The macOS side of lib/platform/macos_platform.dart.
class PlatformChannel {
  weak var window: NSWindow?
  private let channel: FlutterMethodChannel
  private let menu: MainMenu

  init(messenger: FlutterBinaryMessenger, menu: MainMenu) {
    self.menu = menu
    channel = FlutterMethodChannel(name: "navify/platform", binaryMessenger: messenger)
    menu.onCommand = { [channel] name in channel.invokeMethod("menu", arguments: name) }
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let key = arguments["key"] as? String ?? ""
    switch call.method {
    case "start":
      do { result(try start()) } catch {
        result(FlutterError(code: "start", message: error.localizedDescription, details: nil))
      }
    case "readSecret":
      inBackground(result) { Keychain.read(key) }
    case "writeSecret":
      let value = arguments["value"] as? String ?? ""
      inBackground(result) { (Keychain.write(key, value), nil) }
    case "deleteSecret":
      inBackground(result) { (Keychain.delete(key), nil) }
    case "updateMenu":
      menu.signedIn = arguments["signedIn"] as? Bool ?? false
      menu.typing = arguments["typing"] as? Bool ?? false
      result(nil)
    case "startDrag":
      if let event = NSApp.currentEvent { window?.performDrag(with: event) }
      result(nil)
    case "titleBarDoubleClick":
      if UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") == "Minimize" {
        window?.performMiniaturize(nil)
      } else {
        window?.performZoom(nil)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The Keychain may ask the user first, and the window must not freeze
  /// meanwhile.
  private func inBackground(
    _ result: @escaping FlutterResult, _ work: @escaping () -> (OSStatus, String?)
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let (status, value) = work()
      DispatchQueue.main.async {
        if status == errSecSuccess || status == errSecItemNotFound {
          result(value)
        } else {
          let message = SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status)"
          result(FlutterError(code: "keychain", message: message, details: nil))
        }
      }
    }
  }

  private func start() throws -> [String: Any?] {
    let bundle = Bundle.main
    let files = FileManager.default
    func folder(_ directory: FileManager.SearchPathDirectory) throws -> URL {
      let url = try files.url(for: directory, in: .userDomainMask, appropriateFor: nil, create: true)
        .appendingPathComponent(bundle.bundleIdentifier!)
      try files.createDirectory(at: url, withIntermediateDirectories: true)
      return url
    }
    let data = try folder(.applicationSupportDirectory)
    let cache = try folder(.cachesDirectory)
    return [
      "data": data.path,
      "cache": cache.path,
      "version": bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      "authorities": exportAuthorities(to: cache.appendingPathComponent("authorities.pem")),
    ]
  }

  /// mpv has its own list of public authorities and does not look into the
  /// Keychain. This hands it those that the user or an administrator added
  /// there and marked as trusted.
  private func exportAuthorities(to file: URL) -> String? {
    var pem = ""
    for domain in [SecTrustSettingsDomain.user, .admin] {
      var found: CFArray?
      guard SecTrustSettingsCopyCertificates(domain, &found) == errSecSuccess,
        let certificates = found as? [SecCertificate]
      else { continue }
      for certificate in certificates where isTrusted(certificate) {
        let data = SecCertificateCopyData(certificate) as Data
        let body = data.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        pem += "-----BEGIN CERTIFICATE-----\n\(body)\n-----END CERTIFICATE-----\n"
      }
    }
    try? FileManager.default.removeItem(at: file)
    if pem.isEmpty { return nil }
    return (try? pem.write(to: file, atomically: true, encoding: .utf8)).map { file.path }
  }

  /// The list also has certificates the user marked as never trusted, so the
  /// system has the last word.
  private func isTrusted(_ certificate: SecCertificate) -> Bool {
    var trust: SecTrust?
    let policy = SecPolicyCreateSSL(true, nil)
    guard SecTrustCreateWithCertificates(certificate, policy, &trust) == errSecSuccess,
      let trust
    else { return false }
    return SecTrustEvaluateWithError(trust, nil)
  }
}

/// Passwords in the login keychain. The newer "data protection" keychain needs
/// an entitlement that only builds signed with a paid certificate can have.
enum Keychain {
  private static func query(_ key: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier!,
      kSecAttrAccount as String: key,
    ]
  }

  static func read(_ key: String) -> (OSStatus, String?) {
    var query = query(key)
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    return (status, (item as? Data).flatMap { String(data: $0, encoding: .utf8) })
  }

  /// Replaces the item instead of changing it. That way it belongs to this
  /// version of the app, and macOS does not ask about it again.
  static func write(_ key: String, _ value: String) -> OSStatus {
    let deleted = delete(key)
    guard deleted == errSecSuccess || deleted == errSecItemNotFound else { return deleted }
    var item = query(key)
    item[kSecAttrLabel as String] = Bundle.main.object(forInfoDictionaryKey: "CFBundleName")
    item[kSecValueData as String] = Data(value.utf8)
    return SecItemAdd(item as CFDictionary, nil)
  }

  static func delete(_ key: String) -> OSStatus { SecItemDelete(query(key) as CFDictionary) }
}
