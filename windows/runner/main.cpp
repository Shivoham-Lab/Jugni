#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {
// Only interactive windows register this property. A scheduled sync has no UI.
constexpr wchar_t kPlayerWindow[] = L"Shivoham.Jugni.Player";
bool StartPlayer() {
  for (int attempt = 0; attempt < 200; ++attempt) {
    HANDLE player = CreateMutexW(nullptr, FALSE, L"Local\\JugniInteractivePlayer");
    if (!player) return false;
    // The first launch keeps the handle for the entire process lifetime.
    if (GetLastError() != ERROR_ALREADY_EXISTS) return true;
    CloseHandle(player);
    HWND other = nullptr;
    while ((other = FindWindowExW(nullptr, other, L"FLUTTER_RUNNER_WIN32_WINDOW",
                                  nullptr)) != nullptr) {
      if (!GetPropW(other, kPlayerWindow)) continue;
      DWORD owner = 0;
      GetWindowThreadProcessId(other, &owner);
      if (owner) AllowSetForegroundWindow(owner);
      if (PostMessageW(other, RegisterWindowMessageW(kPlayerWindow), 0, 0))
        return false;
    }
    // The first process may still be initializing Flutter.
    Sleep(50);
  }
  return false;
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

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool sync = command_line_arguments.size() == 1 &&
                    command_line_arguments[0] == "--scheduled-sync";
  // Keep the handle until process exit. The active player owns its own timer.
  HANDLE guard = CreateMutexW(nullptr, FALSE, L"Local\\JugniPlayerActive");
  if (sync && (!guard || GetLastError() == ERROR_ALREADY_EXISTS)) return 0;
  if (!sync && !StartPlayer()) return 0;

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Jugni", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  if (!sync) SetPropW(window.GetHandle(), kPlayerWindow, reinterpret_cast<HANDLE>(1));

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}

