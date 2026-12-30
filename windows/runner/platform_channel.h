#ifndef RUNNER_PLATFORM_CHANNEL_H_
#define RUNNER_PLATFORM_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// The same in every version: the password, the settings and the installer
// find each other by it.
inline constexpr wchar_t kAppId[] = L"net.delosss.home.navify";

// The Windows side of lib/platform/windows_platform.dart.
class PlatformChannel {
 public:
  explicit PlatformChannel(flutter::BinaryMessenger* messenger);

  // Sends a command from the tray menu to Dart by its name there.
  void Send(const std::string& command);

  bool close_to_tray() const { return close_to_tray_; }
  bool signed_in() const { return signed_in_; }

  // Called when the user changes what closing the window does.
  void OnTrayChanged(std::function<void()> callback) {
    tray_changed_ = std::move(callback);
  }

 private:
  using Value = flutter::EncodableValue;

  void Handle(const flutter::MethodCall<Value>& call,
              std::unique_ptr<flutter::MethodResult<Value>> result);

  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
  std::function<void()> tray_changed_;
  bool close_to_tray_ = false;
  bool signed_in_ = false;
};

#endif  // RUNNER_PLATFORM_CHANNEL_H_
