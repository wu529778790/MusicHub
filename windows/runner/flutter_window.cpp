#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Startup failure message. Not compiled with /utf-8: ASCII-only, Chinese as
// \u escapes.
const wchar_t kStartupFailedTitle[] = L"MusicHub \u542f\u52a8\u5931\u8d25";
const wchar_t kNoFirstFrameBody[] =
    L"MusicHub \u672a\u80fd\u6b63\u5e38\u52a0\u8f7d\u754c\u9762\u3002\n\n"
    L"\u8bf7\u786e\u8ba4\u5df2\u628a\u538b\u7f29\u5305\u5b8c\u6574\u89e3\u538b\u5230"
    L"\u53ef\u5199\u76ee\u5f55\u540e\u518d\u8fd0\u884c\uff1amusichub.exe \u5fc5"
    L"\u987b\u548c data \u6587\u4ef6\u5939\u3001\u6240\u6709 dll \u653e\u5728\u4e00"
    L"\u8d77\u3002\u6587\u4ef6\u9f50\u5168\u4ecd\u51fa\u73b0\u6b64\u63d0\u793a\u65f6"
    L"\uff0c\u8bf7\u91cd\u65b0\u4e0b\u8f7d\u6700\u65b0\u7248\u672c\u3002\n\n"
    L"\u3010\u786e\u5b9a\u3011\u9000\u51fa\u7a0b\u5e8f\u3000\u3010\u53d6\u6d88\u3011"
    L"\u7ee7\u7eed\u7b49\u5f85";

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    KillTimer(GetHandle(), kStartupWatchdogTimerId);
    this->Show();
  });

  // The window is shown only once the first frame is rendered (avoids a white
  // flash). But if the Dart side fails to start (missing assets, main()
  // throwing) there is never a first frame -- to the user that is
  // "double-click and nothing happens", with nothing to go on. Fallback: when
  // the grace period runs out, show the window anyway and explain.
  SetTimer(GetHandle(), kStartupWatchdogTimerId, kStartupWatchdogMs, nullptr);

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  KillTimer(GetHandle(), kStartupWatchdogTimerId);
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_TIMER:
      if (wparam == kStartupWatchdogTimerId) {
        KillTimer(hwnd, kStartupWatchdogTimerId);
        Show();
        // OK quits; Cancel keeps the window -- in case the first frame is
        // merely slow (very slow machine), later frames still render.
        if (MessageBox(hwnd, kNoFirstFrameBody, kStartupFailedTitle,
                       MB_OKCANCEL | MB_ICONERROR | MB_SETFOREGROUND) == IDOK) {
          PostQuitMessage(EXIT_FAILURE);
        }
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
