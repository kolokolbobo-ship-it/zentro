#ifndef RUNNER_YOUTUBE_SESSION_H_
#define RUNNER_YOUTUBE_SESSION_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <wrl/client.h>

#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "WebView2.h"

// The person's YouTube session, in a WebView2 of its own. They sign in on
// Google's page, and the cookies stay in the WebView2 profile: Dart only gets
// the answers of youtube.com. See
// lib/data/youtube_account/youtube_session.dart.
class YouTubeSession {
 public:
  YouTubeSession(flutter::FlutterEngine* engine, HWND owner);
  ~YouTubeSession();

  YouTubeSession(const YouTubeSession&) = delete;
  YouTubeSession& operator=(const YouTubeSession&) = delete;

 private:
  using Result = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>;
  using Then = std::function<void(HRESULT)>;

  // A window with a WebView2 in it.
  struct View {
    HWND window = nullptr;
    Microsoft::WRL::ComPtr<ICoreWebView2Controller> controller;
    Microsoft::WRL::ComPtr<ICoreWebView2> web;
  };

  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam,
                                     LPARAM lparam);
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              Result result);
  void WithEnvironment(const std::wstring& folder, Then then);
  void Open(View* view, HWND window, Then then);
  void SignIn(const std::wstring& title, Result result);
  void LookForSession();
  void EndSignIn(bool signed_in);
  void Evaluate(const std::wstring& script, Result result);
  void Run(const std::wstring& script, Result result);
  void PageReady(HRESULT status);
  void ClosePage();
  static void Close(View* view);

  HWND owner_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  Microsoft::WRL::ComPtr<ICoreWebView2Environment> environment_;

  View sign_in_;
  int returns_ = 0;
  std::wstring title_;
  Result sign_in_result_;

  View page_;
  bool page_opening_ = false;
  bool page_ready_ = false;
  std::vector<std::pair<std::wstring, Result>> waiting_;

  // Answers of WebView2 that arrive after this object is gone do nothing.
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
};

#endif  // RUNNER_YOUTUBE_SESSION_H_
