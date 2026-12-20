#pragma once
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shellapi.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>

class MediaControls {
 public:
  MediaControls(HWND parent, flutter::BinaryMessenger* messenger);
  ~MediaControls();
  bool Handle(UINT message, WPARAM command, LPARAM detail);

 private:
  HWND window_;
  WINDOWPLACEMENT saved_{};
  bool compact_ = false;
  bool auto_mini_ = true;
  bool pin_ = true;
  void Compact(bool enabled);
  NOTIFYICONDATAW tray_{};
  bool hide_on_close_ = false;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  winrt::Windows::Media::SystemMediaTransportControls controls_{nullptr};
  winrt::event_token token_{};
};
