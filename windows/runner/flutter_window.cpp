#include "flutter_window.h"

#include <flutter_windows.h>
#include <shellapi.h>
#include <windowsx.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring RegistryKey() { return std::wstring(L"Software\\") + kAppId; }

// Explorer sends it after a restart, when it has forgotten all icons.
UINT TaskbarMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"TaskbarCreated");
  return message;
}

}  // namespace

UINT ShowMessage() {
  static const UINT message =
      ::RegisterWindowMessageW((std::wstring(kAppId) + L".show").c_str());
  return message;
}

UINT QuitMessage() {
  static const UINT message =
      ::RegisterWindowMessageW((std::wstring(kAppId) + L".quit").c_str());
  return message;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  const int show = RestorePlace();

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  const auto start = [this, &frame]() {
    flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
        frame.right - frame.left, frame.bottom - frame.top, project_);
    return flutter_controller_->engine() && flutter_controller_->view();
  };
  if (!start()) {
    // Impeller needs a graphics driver that an old computer, a virtual machine
    // or a remote desktop may lack. Skia can draw without one.
    flutter_controller_ = nullptr;
    project_.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
    if (!start()) return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  channel_ = std::make_unique<PlatformChannel>(
      flutter_controller_->engine()->messenger());
  channel_->OnTrayChanged([this]() {
    if (channel_->close_to_tray()) {
      tray_.Show(GetHandle());
    } else {
      tray_.Hide();
      // Without the icon there would be no way back to a hidden window.
      if (!::IsWindowVisible(GetHandle())) BringUp();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback(
      [this, show]() { ::ShowWindow(GetHandle(), show); });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  tray_.Hide();
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before Flutter, which would take closing for the end of the app.
  if (message == WM_CLOSE && !quitting_ && channel_ &&
      channel_->close_to_tray()) {
    SavePlace();
    ::ShowWindow(hwnd, SW_HIDE);
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_GETMINMAXINFO: {
      const UINT dpi = FlutterDesktopGetDpiForHWND(hwnd);
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = ::MulDiv(900, dpi, 96);
      info->ptMinTrackSize.y = ::MulDiv(600, dpi, 96);
      return 0;
    }
    case WM_ENDSESSION:
      if (wparam) SavePlace();
      break;
    case WM_DESTROY:
      SavePlace();
      break;
    case TrayIcon::kMessage:
      OnTray(LOWORD(lparam),
             POINT{GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam)});
      return 0;
  }
  if (message == ShowMessage()) {
    BringUp();
    return 0;
  }
  if (message == QuitMessage()) {
    Quit();
    return 0;
  }
  if (message == TaskbarMessage() && channel_ && channel_->close_to_tray()) {
    tray_.Show(hwnd);
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::BringUp() {
  const HWND window = GetHandle();
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
  if (flutter_controller_) flutter_controller_->ForceRedraw();
}

void FlutterWindow::Quit() {
  quitting_ = true;
  // Lets Dart save the position in the song first.
  ::PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
}

void FlutterWindow::OnTray(UINT event, POINT position) {
  if (event == NIN_SELECT || event == NIN_KEYSELECT) {
    BringUp();
    return;
  }
  if (event != WM_CONTEXTMENU || !channel_) return;

  enum { kOpen = 1, kPlay, kNext, kPrevious, kQuit };
  const UINT playback =
      MF_STRING | (channel_->signed_in() ? MF_ENABLED : MF_GRAYED);
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kOpen, L"Open");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, playback, kPlay, L"Play or Pause");
  ::AppendMenuW(menu, playback, kNext, L"Next");
  ::AppendMenuW(menu, playback, kPrevious, L"Previous");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kOpen, FALSE);
  // Without this the menu would stay open after a click elsewhere.
  ::SetForegroundWindow(GetHandle());
  const int chosen =
      ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, position.x,
                       position.y, 0, GetHandle(), nullptr);
  ::DestroyMenu(menu);
  switch (chosen) {
    case kOpen:
      BringUp();
      break;
    case kPlay:
      channel_->Send("playPause");
      break;
    case kNext:
      channel_->Send("next");
      break;
    case kPrevious:
      channel_->Send("previous");
      break;
    case kQuit:
      Quit();
      break;
  }
}

void FlutterWindow::SavePlace() {
  WINDOWPLACEMENT place = {};
  place.length = sizeof(place);
  if (!GetHandle() || !::GetWindowPlacement(GetHandle(), &place)) return;
  ::RegSetKeyValueW(HKEY_CURRENT_USER, RegistryKey().c_str(), L"Window",
                    REG_BINARY, &place, sizeof(place));
}

int FlutterWindow::RestorePlace() {
  WINDOWPLACEMENT place = {};
  DWORD size = sizeof(place);
  if (::RegGetValueW(HKEY_CURRENT_USER, RegistryKey().c_str(), L"Window",
                     RRF_RT_REG_BINARY, nullptr, &place,
                     &size) != ERROR_SUCCESS ||
      size != sizeof(place) || place.length != sizeof(place)) {
    return SW_SHOWNORMAL;
  }
  const bool maximized =
      place.showCmd == SW_SHOWMAXIMIZED ||
      (place.showCmd == SW_SHOWMINIMIZED &&
       (place.flags & WPF_RESTORETOMAXIMIZED) != 0);
  place.showCmd = SW_HIDE;
  place.flags = 0;
  // Windows moves it back if that monitor is gone.
  ::SetWindowPlacement(GetHandle(), &place);
  return maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
}
