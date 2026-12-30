#include "tray_icon.h"

#include <shellapi.h>

#include "resource.h"

namespace {

NOTIFYICONDATAW DataFor(HWND window) {
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = 1;
  return data;
}

}  // namespace

TrayIcon::~TrayIcon() { Hide(); }

void TrayIcon::Show(HWND window) {
  NOTIFYICONDATAW data = DataFor(window);
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kMessage;
  data.hIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
  ::GetWindowTextW(window, data.szTip, ARRAYSIZE(data.szTip));
  // Fails when the icon is there already, which is fine.
  ::Shell_NotifyIconW(NIM_ADD, &data);
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
  window_ = window;
}

void TrayIcon::Hide() {
  if (!window_) return;
  NOTIFYICONDATAW data = DataFor(window_);
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  window_ = nullptr;
}
