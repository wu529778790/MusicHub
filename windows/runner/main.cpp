#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>
#include <cwchar>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Startup failure messages. The project is not compiled with /utf-8, so MSVC
// decodes sources in the system code page: keep this file ASCII-only and spell
// the Chinese text as \u escapes.
const wchar_t kStartupFailedTitle[] = L"MusicHub \u542f\u52a8\u5931\u8d25";
const wchar_t kAssetsMissingBody[] =
    L"MusicHub \u7f3a\u5c11\u8fd0\u884c\u6240\u9700\u7684\u6587\u4ef6\uff08data \u6587\u4ef6"
    L"\u5939\uff09\u3002\n\n\u8bf7\u628a\u538b\u7f29\u5305\u5b8c\u6574\u89e3\u538b\u5230\u4e00"
    L"\u4e2a\u6587\u4ef6\u5939\u540e\u518d\u8fd0\u884c\uff0c\u8bf7\u52ff\u53ea\u628a "
    L"musichub.exe \u62f7\u51fa\u6765\u5355\u72ec\u8fd0\u884c\uff1b\u6216\u91cd\u65b0\u4e0b"
    L"\u8f7d\u6700\u65b0\u7248\u672c\u3002";
const wchar_t kCreateFailedBody[] =
    L"MusicHub \u521d\u59cb\u5316\u5931\u8d25\uff0c\u65e0\u6cd5\u521b\u5efa\u7a97\u53e3\u3002\n\n"
    L"\u8bf7\u786e\u8ba4\u5df2\u628a\u538b\u7f29\u5305\u5b8c\u6574\u89e3\u538b\u540e\u518d\u8fd0"
    L"\u884c\uff0c\u6216\u91cd\u65b0\u4e0b\u8f7d\u6700\u65b0\u7248\u672c\u3002";

// Center the window on the primary monitor's work area (the template opens it
// at the top-left corner, (10,10)). Win32Window::Create scales the origin by
// the target monitor's DPI, so compute the position in physical pixels and
// divide it back out; Point is unsigned, hence the clamp to 0.
Win32Window::Point CenteredOrigin(Win32Window::Size size) {
  RECT work{};
  if (!SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0)) {
    return Win32Window::Point(10, 10);
  }
  const POINT top_left{};
  const double scale =
      FlutterDesktopGetDpiForMonitor(
          MonitorFromPoint(top_left, MONITOR_DEFAULTTOPRIMARY)) /
      96.0;
  const int free_x = std::max<int>(
      0, static_cast<int>(work.right - work.left - size.width * scale));
  const int free_y = std::max<int>(
      0, static_cast<int>(work.bottom - work.top - size.height * scale));
  return Win32Window::Point(static_cast<unsigned int>(free_x / 2 / scale),
                            static_cast<unsigned int>(free_y / 2 / scale));
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Portable zip: data/ and the DLLs are resolved relative to the working
  // directory, which is not the exe's folder when launched from a shortcut or
  // "Run as". Anchor to the exe's directory first.
  wchar_t exe_path[MAX_PATH]{};
  const DWORD exe_len = GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (exe_len > 0 && exe_len < MAX_PATH) {
    if (wchar_t* slash = wcsrchr(exe_path, L'\\')) {
      *slash = L'\0';
      SetCurrentDirectoryW(exe_path);
    }
  }

  // Without data/ the engine dies inside flutter_windows.dll before any of our
  // fallbacks can run (user copied only the exe out of the zip). Catch that up
  // front with a hint instead.
  if (GetFileAttributesW(L"data\\icudtl.dat") == INVALID_FILE_ATTRIBUTES ||
      GetFileAttributesW(L"data\\flutter_assets") == INVALID_FILE_ATTRIBUTES) {
    MessageBox(nullptr, kAssetsMissingBody, kStartupFailedTitle,
               MB_OK | MB_ICONERROR | MB_SETFOREGROUND);
    return EXIT_FAILURE;
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"MusicHub", CenteredOrigin(size), size)) {
    // The template returns EXIT_FAILURE silently here -- to the user that is
    // "double-click and nothing happens". At least say what went wrong.
    MessageBox(nullptr, kCreateFailedBody, kStartupFailedTitle,
               MB_OK | MB_ICONERROR | MB_SETFOREGROUND);
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
