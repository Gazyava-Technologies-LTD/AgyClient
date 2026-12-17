#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <shellapi.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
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
  void CreateTrayIcon();
  void RemoveTrayIcon();
  void HideToTray();
  void ShowFromTray();
  void ShowTrayContextMenu();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native file drag-and-drop channel (WM_DROPFILES -> Dart).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> drop_channel_;

  // Native Windows System Tray channel (WM_CLOSE -> hide to tray).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> tray_channel_;

  NOTIFYICONDATAW tray_icon_{};
  bool tray_icon_added_ = false;
  bool force_quit_ = false;
  bool in_tray_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
