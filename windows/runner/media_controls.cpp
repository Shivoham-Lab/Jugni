#include "media_controls.h"
#include <SystemMediaTransportControlsInterop.h>
#include "resource.h"
#include <winrt/Windows.Networking.Connectivity.h>

using namespace winrt::Windows::Media;
namespace {
constexpr UINT kTray = WM_APP + 137;
constexpr UINT kCommand = WM_APP + 138;
enum Action { ShowPlayer = 1, Previous, Toggle, Next, Quit, Play, Pause };
}

MediaControls::MediaControls(HWND parent, flutter::BinaryMessenger* messenger)
    : window_(parent), channel_(messenger, "jugni/desktop",
                                &flutter::StandardMethodCodec::GetInstance()) {
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = parent;
  tray_.uID = 1;
  tray_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_.uCallbackMessage = kTray;
  tray_.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_.szTip, L"Jugni");
  const bool tray_ready = parent && Shell_NotifyIconW(NIM_ADD, &tray_) != FALSE;

  try {
    if (parent) {
    auto factory = winrt::get_activation_factory<SystemMediaTransportControls,
                                                ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(factory->GetForWindow(
        parent, winrt::guid_of<SystemMediaTransportControls>(),
        winrt::put_abi(controls_)));
    controls_.IsPlayEnabled(true);
    controls_.IsPauseEnabled(true);
    controls_.IsNextEnabled(true);
    controls_.IsPreviousEnabled(true);
    token_ = controls_.ButtonPressed([parent](auto const&, auto const& args) {
      using Button = SystemMediaTransportControlsButton;
      switch (args.Button()) {
        case Button::Play: PostMessage(parent, kCommand, Play, 0); break;
        case Button::Pause: PostMessage(parent, kCommand, Pause, 0); break;
        case Button::Next: PostMessage(parent, kCommand, Next, 0); break;
        case Button::Previous: PostMessage(parent, kCommand, Previous, 0); break;
        default: break;
      }
    });
    }
  } catch (const winrt::hresult_error&) {
    controls_ = nullptr;  // Some Windows editions lack media integration.
  }
  channel_.SetMethodCallHandler([this, tray_ready](const auto& call, auto result) {
    if (call.method_name() == "conditions") {
      SYSTEM_POWER_STATUS power{};
      bool plugged = GetSystemPowerStatus(&power) && power.ACLineStatus == 1;
      bool wifi = false;
      try {
        auto profile = winrt::Windows::Networking::Connectivity::NetworkInformation::GetInternetConnectionProfile();
        wifi = profile && profile.IsWlanConnectionProfile();
      } catch (const winrt::hresult_error&) {}
      result->Success(flutter::EncodableValue((wifi ? 1 : 0) | (plugged ? 2 : 0)));
      return;
    }
    if (call.method_name() == "drag") {
      ReleaseCapture();
      PostMessage(window_, WM_NCLBUTTONDOWN, HTCAPTION, GetMessagePos());
      result->Success();
      return;
    }
    if (call.method_name() == "maximize" || call.method_name() == "minimize" ||
        call.method_name() == "close") {
      const WPARAM command = call.method_name() == "close" ? SC_CLOSE :
          call.method_name() == "minimize" ? SC_MINIMIZE :
          (IsZoomed(window_) ? SC_RESTORE : SC_MAXIMIZE);
      PostMessage(window_, WM_SYSCOMMAND, command, 0);
      result->Success();
      return;
    }
    if (call.method_name() == "compact") {
      Compact(!compact_);
      result->Success();
      return;
    }
    using List = flutter::EncodableList;
    if (call.method_name() != "state" || !call.arguments()) {
      result->NotImplemented();
      return;
    }
    const auto& values = std::get<List>(*call.arguments());
    hide_on_close_ = tray_ready && std::get<bool>(values.at(0));
    auto_mini_ = std::get<bool>(values.at(4));
    pin_ = std::get<bool>(values.at(5));
    if (controls_) {
      try {
        const auto title = winrt::to_hstring(std::get<std::string>(values.at(1)));
        controls_.IsEnabled(!title.empty());
        auto updater = controls_.DisplayUpdater();
        updater.Type(MediaPlaybackType::Music);
        updater.MusicProperties().Title(title);
        updater.MusicProperties().Artist(winrt::to_hstring(std::get<std::string>(values.at(2))));
        updater.Update();
        controls_.PlaybackStatus(std::get<bool>(values.at(3))
            ? MediaPlaybackStatus::Playing : MediaPlaybackStatus::Paused);
      } catch (const winrt::hresult_error&) {
        OutputDebugStringW(L"Jugni: media overlay unavailable");
      }
    }
    result->Success();
  });
}

MediaControls::~MediaControls() {
  channel_.SetMethodCallHandler(nullptr);
  if (controls_ && token_.value) controls_.ButtonPressed(token_);
  Shell_NotifyIconW(NIM_DELETE, &tray_);
}

void MediaControls::Compact(bool enabled) {
  if (enabled == compact_) return;
  compact_ = enabled;
  if (enabled) {
    saved_.length = sizeof(saved_);
    GetWindowPlacement(window_, &saved_);
    MONITORINFO monitor{};
    monitor.cbSize = sizeof(monitor);
    GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &monitor);
    if (IsZoomed(window_) || IsIconic(window_)) ShowWindow(window_, SW_RESTORE);
    const int dpi = static_cast<int>(GetDpiForWindow(window_));
    const int width = MulDiv(438, dpi, 96);
    const int height = MulDiv(214, dpi, 96);
    SetWindowPos(window_, pin_ ? HWND_TOPMOST : HWND_NOTOPMOST,
        monitor.rcWork.right - width - 20, monitor.rcWork.bottom - height - 20,
        width, height, SWP_SHOWWINDOW);
  } else {
    SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
    SetWindowPlacement(window_, &saved_);
  }
  channel_.InvokeMethod("compactChanged", std::make_unique<flutter::EncodableValue>(enabled));
}

bool MediaControls::Handle(UINT message, WPARAM command, LPARAM detail) {
  static const UINT activate = RegisterWindowMessageW(L"Shivoham.Jugni.Player");
  if (activate && message == activate && window_) {
    message = kCommand;
    command = ShowPlayer;
  }
  if (message == WM_SYSCOMMAND) {
    const auto action = command & 0xfff0;
    if (action == SC_MINIMIZE && auto_mini_ && !compact_) {
      Compact(true);
      return true;
    }
    if (action == SC_MAXIMIZE && compact_) {
      Compact(false);
      return true;
    }
  }
  if (message == WM_CLOSE && hide_on_close_) {
    ShowWindow(window_, SW_HIDE);
    return true;
  }
  if (message == kTray) {
    if (detail == WM_LBUTTONUP) {
      command = ShowPlayer;
    } else if (detail == WM_RBUTTONUP) {
      POINT point{};
      GetCursorPos(&point);
      HMENU menu = CreatePopupMenu();
      AppendMenuW(menu, MF_STRING, ShowPlayer, L"Open Jugni");
      AppendMenuW(menu, MF_STRING, Previous, L"Previous");
      AppendMenuW(menu, MF_STRING, Toggle, L"Play / Pause");
      AppendMenuW(menu, MF_STRING, Next, L"Next");
      AppendMenuW(menu, MF_STRING, Quit, L"Quit");
      SetForegroundWindow(window_);
      command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                               point.x, point.y, 0, window_, nullptr);
      DestroyMenu(menu);
    } else {
      return true;
    }
  } else if (message != kCommand) {
    return false;
  }
  switch (command) {
    case ShowPlayer:
      if (compact_) Compact(false);
      ShowWindow(window_, IsIconic(window_) ? SW_RESTORE : SW_SHOW);
      SetForegroundWindow(window_);
      break;
    case Previous: channel_.InvokeMethod("previous", nullptr); break;
    case Toggle: channel_.InvokeMethod("toggle", nullptr); break;
    case Next: channel_.InvokeMethod("next", nullptr); break;
    case Play: channel_.InvokeMethod("play", nullptr); break;
    case Pause: channel_.InvokeMethod("pause", nullptr); break;
    case Quit:
      hide_on_close_ = false;
      PostMessage(window_, WM_CLOSE, 0, 0);
      break;
  }
  return true;
}
