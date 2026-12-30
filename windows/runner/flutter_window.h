#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "platform_channel.h"
#include "tray_icon.h"
#include "win32_window.h"

// Messages between running copies of the app, and from its installer.
UINT ShowMessage();
UINT QuitMessage();

// The app's window. It remembers its place, and can live on in the tray.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void BringUp();
  void Quit();
  void OnTray(UINT event, POINT position);
  void SavePlace();
  // Returns how to show the window.
  int RestorePlace();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<PlatformChannel> channel_;
  TrayIcon tray_;
  bool quitting_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
