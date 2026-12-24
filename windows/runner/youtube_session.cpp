#include "youtube_session.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <objbase.h>
#include <wrl/event.h>

#include <utility>

using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace {

constexpr wchar_t kWindowClass[] = L"ZentroYouTubeSession";
// Google has left its sign-in; close the window once its answer is over.
constexpr UINT kSignedIn = WM_APP + 1;
constexpr wchar_t kSignIn[] =
    L"https://accounts.google.com/ServiceLogin?service=youtube&passive=true"
    L"&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin"
    L"%3Dtrue%26app%3Ddesktop%26next%3D%252F";
// A page of youtube.com with nothing on it, so no script of theirs runs.
constexpr wchar_t kQuietPage[] = L"https://www.youtube.com/robots.txt";

std::wstring Wide(const std::string& text) {
  if (text.empty()) return {};
  const int size = MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      wide.data(), size);
  return wide;
}

std::string Narrow(const std::wstring& text) {
  if (text.empty()) return {};
  const int size =
      WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                          nullptr, 0, nullptr, nullptr);
  std::string narrow(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      narrow.data(), size, nullptr, nullptr);
  return narrow;
}

std::wstring Argument(const flutter::MethodCall<EncodableValue>& call,
                      const char* name) {
  const auto* arguments = std::get_if<EncodableMap>(call.arguments());
  if (!arguments) return {};
  const auto found = arguments->find(EncodableValue(name));
  if (found == arguments->end()) return {};
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? Wide(*text) : std::wstring();
}

// "https://accounts.google.com/x" -> "accounts.google.com"
std::wstring Host(const std::wstring& url) {
  const size_t start = url.find(L"://");
  if (start == std::wstring::npos) return {};
  const size_t end = url.find_first_of(L"/?#", start + 3);
  return url.substr(start + 3, end == std::wstring::npos ? end : end - start - 3);
}

std::wstring Address(ICoreWebView2* web) {
  LPWSTR raw = nullptr;
  if (FAILED(web->get_Source(&raw)) || !raw) return {};
  std::wstring url(raw);
  CoTaskMemFree(raw);
  return url;
}

void Fail(const std::shared_ptr<flutter::MethodResult<EncodableValue>>& result,
          const char* code, HRESULT status) {
  char text[16];
  snprintf(text, sizeof(text), "0x%08lx", static_cast<unsigned long>(status));
  result->Error(code, text);
}

}  // namespace

YouTubeSession::YouTubeSession(flutter::FlutterEngine* engine, HWND owner)
    : owner_(owner) {
  WNDCLASSW window_class{};
  window_class.lpfnWndProc = WindowProc;
  window_class.hInstance = GetModuleHandle(nullptr);
  window_class.lpszClassName = kWindowClass;
  window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
  window_class.hIcon = reinterpret_cast<HICON>(GetClassLongPtr(owner, GCLP_HICON));
  RegisterClassW(&window_class);

  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      engine->messenger(), "app.zentro/youtube",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    Handle(call, Result(std::move(result)));
  });
}

YouTubeSession::~YouTubeSession() {
  *alive_ = false;
  channel_->SetMethodCallHandler(nullptr);
  Close(&sign_in_);
  Close(&page_);
}

void YouTubeSession::Handle(const flutter::MethodCall<EncodableValue>& call,
                            Result result) {
  const std::string& method = call.method_name();
  if (method == "rest") {
    ClosePage();
    result->Success();
    return;
  }
  if (method != "signIn" && method != "evaluate" && method != "signOut") {
    result->NotImplemented();
    return;
  }
  const std::wstring text =
      Argument(call, method == "signIn" ? "title" : "script");
  WithEnvironment(Argument(call, "folder"), [=](HRESULT status) {
    if (FAILED(status)) {
      Fail(result, "no_browser", status);
    } else if (method == "signIn") {
      SignIn(text, result);
    } else if (method == "evaluate") {
      Evaluate(text, result);
    } else {
      // Clearing needs a page of that profile.
      Evaluate(L"''", std::make_shared<flutter::MethodResultFunctions<EncodableValue>>(
          [=](const EncodableValue*) {
            ComPtr<ICoreWebView2_13> web;
            ComPtr<ICoreWebView2Profile> profile;
            ComPtr<ICoreWebView2Profile2> cleaner;
            HRESULT found = page_.web ? page_.web.As(&web) : E_ABORT;
            if (SUCCEEDED(found)) found = web->get_Profile(&profile);
            if (SUCCEEDED(found)) found = profile.As(&cleaner);
            if (SUCCEEDED(found)) {
              auto alive = alive_;
              found = cleaner->ClearBrowsingDataAll(
                  Callback<ICoreWebView2ClearBrowsingDataCompletedHandler>(
                      [=](HRESULT cleared) -> HRESULT {
                        if (!*alive) return S_OK;
                        ClosePage();
                        if (FAILED(cleared)) Fail(result, "unreachable", cleared);
                        else result->Success();
                        return S_OK;
                      }).Get());
            }
            if (FAILED(found)) Fail(result, "unreachable", found);
          },
          [=](const std::string& code, const std::string& message,
              const EncodableValue*) { result->Error(code, message); },
          nullptr));
    }
  });
}

void YouTubeSession::WithEnvironment(const std::wstring& folder, Then then) {
  if (environment_) {
    then(S_OK);
    return;
  }
  auto alive = alive_;
  const HRESULT started = CreateCoreWebView2EnvironmentWithOptions(
      nullptr, folder.c_str(), nullptr,
      Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
          [=](HRESULT status, ICoreWebView2Environment* environment) -> HRESULT {
            if (!*alive) return S_OK;
            if (SUCCEEDED(status)) environment_ = environment;
            then(status);
            return S_OK;
          }).Get());
  if (FAILED(started)) then(started);
}

void YouTubeSession::Open(View* view, HWND window, Then then) {
  view->window = window;
  auto alive = alive_;
  const HRESULT started = environment_->CreateCoreWebView2Controller(
      window,
      Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
          [=](HRESULT status, ICoreWebView2Controller* controller) -> HRESULT {
            if (!*alive) return S_OK;
            // Closed again before it was ready.
            if (view->window != window) {
              if (controller) controller->Close();
              return S_OK;
            }
            if (SUCCEEDED(status)) {
              view->controller = controller;
              status = controller->get_CoreWebView2(&view->web);
            }
            if (SUCCEEDED(status)) {
              ComPtr<ICoreWebView2Settings> settings;
              if (SUCCEEDED(view->web->get_Settings(&settings))) {
                settings->put_AreDevToolsEnabled(FALSE);
                settings->put_AreHostObjectsAllowed(FALSE);
                settings->put_IsWebMessageEnabled(FALSE);
              }
            }
            then(status);
            return S_OK;
          }).Get());
  if (FAILED(started)) then(started);
}

void YouTubeSession::SignIn(const std::wstring& title, Result result) {
  if (sign_in_result_) {
    SetForegroundWindow(sign_in_.window);
    result->Success(EncodableValue(false));
    return;
  }
  // Only one view at a time: the answers depend on who is signed in.
  ClosePage();
  sign_in_result_ = result;
  title_ = title;

  RECT around{};
  GetWindowRect(owner_, &around);
  const double scale = GetDpiForWindow(owner_) / 96.0;
  const int width = static_cast<int>(520 * scale);
  const int height = static_cast<int>(720 * scale);
  HWND window = CreateWindowExW(
      0, kWindowClass, title.c_str(), WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
      (std::max)(0L, (around.left + around.right - width) / 2),
      (std::max)(0L, (around.top + around.bottom - height) / 2), width, height,
      owner_, nullptr, GetModuleHandle(nullptr), this);
  ShowWindow(window, SW_SHOW);

  Open(&sign_in_, window, [this](HRESULT status) {
    if (FAILED(status)) {
      auto waiting = std::exchange(sign_in_result_, nullptr);
      Close(&sign_in_);
      if (waiting) Fail(waiting, "no_browser", status);
      return;
    }
    RECT inside{};
    GetClientRect(sign_in_.window, &inside);
    sign_in_.controller->put_Bounds(inside);
    EventRegistrationToken token;
    sign_in_.web->add_NavigationStarting(
        Callback<ICoreWebView2NavigationStartingEventHandler>(
            [](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
              LPWSTR raw = nullptr;
              if (SUCCEEDED(args->get_Uri(&raw)) && raw) {
                // Nothing here needs another app or an unencrypted page.
                if (wcsncmp(raw, L"https://", 8) != 0) args->put_Cancel(TRUE);
                CoTaskMemFree(raw);
              }
              return S_OK;
            }).Get(), &token);
    sign_in_.web->add_SourceChanged(
        Callback<ICoreWebView2SourceChangedEventHandler>(
            [this](ICoreWebView2*, ICoreWebView2SourceChangedEventArgs*) -> HRESULT {
              LookForSession();
              return S_OK;
            }).Get(), &token);
    returns_ = 0;
    sign_in_.web->Navigate(kSignIn);
    sign_in_.controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
  });
}

// Back on YouTube, and Google has left its sign-in there.
void YouTubeSession::LookForSession() {
  if (!sign_in_.web) return;
  const std::wstring url = Address(sign_in_.web.Get());
  const std::wstring host = Host(url);
  // The address is shown, so that people can see whose page it is.
  SetWindowTextW(sign_in_.window, (host + L" - " + title_).c_str());
  // After the password Google may stop at its security checkup, where the way
  // to YouTube is a link at the very bottom. Not forever, should it insist.
  if (host == L"myaccount.google.com" && returns_ < 3) {
    returns_++;
    sign_in_.web->Navigate(kSignIn);
    return;
  }
  if (host != L"www.youtube.com" && host != L"m.youtube.com") return;
  if (url.find(L"/signin") != std::wstring::npos) return;

  ComPtr<ICoreWebView2_2> web;
  ComPtr<ICoreWebView2CookieManager> cookies;
  if (FAILED(sign_in_.web.As(&web)) || FAILED(web->get_CookieManager(&cookies))) return;
  auto alive = alive_;
  cookies->GetCookies(
      L"https://www.youtube.com",
      Callback<ICoreWebView2GetCookiesCompletedHandler>(
          [=](HRESULT status, ICoreWebView2CookieList* list) -> HRESULT {
            if (!*alive || FAILED(status) || !list) return S_OK;
            UINT count = 0;
            list->get_Count(&count);
            for (UINT i = 0; i < count; i++) {
              ComPtr<ICoreWebView2Cookie> cookie;
              LPWSTR name = nullptr;
              if (FAILED(list->GetValueAtIndex(i, &cookie)) ||
                  FAILED(cookie->get_Name(&name)) || !name) {
                continue;
              }
              const bool found = wcscmp(name, L"SAPISID") == 0;
              CoTaskMemFree(name);
              if (found) {
                PostMessage(sign_in_.window, kSignedIn, 0, 0);
                break;
              }
            }
            return S_OK;
          }).Get());
}

void YouTubeSession::EndSignIn(bool signed_in) {
  auto waiting = std::exchange(sign_in_result_, nullptr);
  if (!waiting) return;
  Close(&sign_in_);
  SetForegroundWindow(owner_);
  waiting->Success(EncodableValue(signed_in));
}

void YouTubeSession::Evaluate(const std::wstring& script, Result result) {
  if (page_ready_) {
    Run(script, result);
    return;
  }
  waiting_.emplace_back(script, result);
  if (page_opening_) return;
  page_opening_ = true;
  // Never shown. A window of its own, because a message-only one has no size.
  HWND window = CreateWindowExW(0, kWindowClass, L"", WS_POPUP, 0, 0, 400, 300,
                                nullptr, nullptr, GetModuleHandle(nullptr), nullptr);
  Open(&page_, window, [this](HRESULT status) {
    if (FAILED(status)) {
      PageReady(status);
      return;
    }
    page_.controller->put_IsVisible(FALSE);
    EventRegistrationToken token;
    page_.web->add_NavigationCompleted(
        Callback<ICoreWebView2NavigationCompletedEventHandler>(
            [this](ICoreWebView2*, ICoreWebView2NavigationCompletedEventArgs* args) -> HRESULT {
              BOOL loaded = FALSE;
              args->get_IsSuccess(&loaded);
              PageReady(loaded ? S_OK : E_FAIL);
              return S_OK;
            }).Get(), &token);
    page_.web->Navigate(kQuietPage);
  });
}

void YouTubeSession::Run(const std::wstring& script, Result result) {
  auto alive = alive_;
  const HRESULT started = page_.web->ExecuteScript(
      script.c_str(),
      Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
          [=](HRESULT status, LPCWSTR json) -> HRESULT {
            if (!*alive) return S_OK;
            if (FAILED(status)) Fail(result, "unreachable", status);
            else result->Success(EncodableValue(Narrow(json ? json : L"null")));
            return S_OK;
          }).Get());
  if (FAILED(started)) Fail(result, "unreachable", started);
}

void YouTubeSession::PageReady(HRESULT status) {
  if (page_ready_) return;
  page_opening_ = false;
  auto waiting = std::exchange(waiting_, {});
  if (SUCCEEDED(status)) {
    page_ready_ = true;
    for (auto& [script, result] : waiting) Run(script, result);
    return;
  }
  Close(&page_);
  for (auto& job : waiting) Fail(job.second, "unreachable", status);
}

void YouTubeSession::ClosePage() {
  Close(&page_);
  page_ready_ = false;
  page_opening_ = false;
  for (auto& job : std::exchange(waiting_, {})) {
    Fail(job.second, "unreachable", E_ABORT);
  }
}

// static
void YouTubeSession::Close(View* view) {
  if (view->controller) view->controller->Close();
  view->controller = nullptr;
  view->web = nullptr;
  if (HWND window = std::exchange(view->window, nullptr)) {
    SetWindowLongPtr(window, GWLP_USERDATA, 0);
    DestroyWindow(window);
  }
}

// static
LRESULT CALLBACK YouTubeSession::WindowProc(HWND window, UINT message,
                                            WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    const auto* created = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(created->lpCreateParams));
  }
  auto* self = reinterpret_cast<YouTubeSession*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
  // Only the sign-in window carries the pointer.
  if (self) {
    if (message == kSignedIn) {
      self->EndSignIn(true);
      return 0;
    }
    if (message == WM_CLOSE) {
      self->EndSignIn(false);
      return 0;
    }
    if (message == WM_SIZE && self->sign_in_.controller) {
      RECT inside{};
      GetClientRect(window, &inside);
      self->sign_in_.controller->put_Bounds(inside);
    }
  }
  return DefWindowProc(window, message, wparam, lparam);
}
