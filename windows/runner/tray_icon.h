#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>

// The app's icon next to the clock.
class TrayIcon {
 public:
  // Sent to the window: LOWORD(lparam) is the event, wparam the position.
  static constexpr UINT kMessage = WM_APP + 1;

  ~TrayIcon();

  void Show(HWND window);
  void Hide();

 private:
  HWND window_ = nullptr;
};

#endif  // RUNNER_TRAY_ICON_H_
