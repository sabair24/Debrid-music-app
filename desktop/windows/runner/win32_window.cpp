#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"
#include "utils.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  // Dit draait één keer: zodra Flutter het eerste beeld getekend heeft (flutter_window.cpp). Maar
  // het venster staat dan al open -- `windowManager.show()` in main.dart toont het eerder -- en
  // SW_SHOWNORMAL zet een venster dat intussen gemaximaliseerd is terug op zijn herstelmaat.
  //
  // **Aangetoond op 05-10-2026**, met de meetregels hieronder in start.log, bij vier starts door de
  // installer (3.9.439, .440, .442, .444): telkens maximaliseert main.dart het venster om +594 ms,
  // tekent Flutter om +719 ms zijn eerste beeld, en staat het daarna op 660,310 1240x820 --
  // "Ervoor: zichtbaar=1 gemaximaliseerd=1 ... Erna: gemaximaliseerd=0". Twee keer maximaliseerde
  // Saber het daarna zelf; twee keer bleef het klein. Dat was "na bijwerken opent hij klein".
  //
  // Dus: staat het venster al open, dan blijft het zoals het is. Alleen een venster dat nog niet
  // zichtbaar is wordt hier getoond, en een dat al gemaximaliseerd is dan gemaximaliseerd.
  const HWND venster = window_handle_;
  const bool was_zichtbaar = ::IsWindowVisible(venster) != FALSE;
  const bool was_gemaximaliseerd = ::IsZoomed(venster) != FALSE;
  const bool voorgrond = ::GetForegroundWindow() == venster;
  if (was_zichtbaar) {
    StartLogRegel(
        "runner: eerste beeld getekend, venster stond al open (gemaximaliseerd=%d voorgrond=%d) "
        "-- niets aan veranderd",
        was_gemaximaliseerd ? 1 : 0, voorgrond ? 1 : 0);
    return true;
  }
  // Windows startte de app bij het aanmelden: klein in de taakbalk, en groot zodra je hem opent. Pas
  // hier, na het eerste beeld: dat wordt zo op de gewone maat getekend en niet op 0x0, en je ziet niets
  // openspringen. SW_SHOWMINNOACTIVE en niet SW_SHOWMINIMIZED: die laatste pakt de voorgrond af van wie
  // al aan het werk is (19-12-2026 gemeten met een los venster; WPF_RESTORETOMAXIMIZED blijft bij beide
  // staan). Daarna gaat het naar het icoontje bij de klok (flutter_window.cpp, NaKleinStarten).
  if (klein_starten_) {
    klein_starten_ = false;
    WINDOWPLACEMENT plek = {};
    plek.length = sizeof(plek);
    ::GetWindowPlacement(venster, &plek);
    plek.showCmd = SW_SHOWMINNOACTIVE;
    plek.flags = WPF_RESTORETOMAXIMIZED;
    const bool gelukt = ::SetWindowPlacement(venster, &plek) != FALSE;
    // Stonden we toch vooraan, dan terug naar wie er stond.
    const bool vooraan = ::GetForegroundWindow() == venster;
    if (gelukt && vooraan && vorige_voorgrond_ != nullptr &&
        ::IsWindow(vorige_voorgrond_) != FALSE) {
      ::SetForegroundWindow(vorige_voorgrond_);
    }
    vorige_voorgrond_ = nullptr;
    StartLogRegel("runner: eerste beeld getekend, gestart met Windows: klein in de taakbalk=%d "
                  "stond vooraan=%d",
                  gelukt && ::IsIconic(venster) != FALSE ? 1 : 0, vooraan ? 1 : 0);
    if (gelukt) {
      NaKleinStarten();
      return true;
    }
  }
  const int stand = was_gemaximaliseerd ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  const BOOL resultaat = ShowWindow(venster, stand);
  RECT maat = {};
  ::GetWindowRect(venster, &maat);
  StartLogRegel(
      "runner: eerste beeld getekend, venster nog dicht: ShowWindow(%s). Erna: gemaximaliseerd=%d, "
      "%ld,%ld %ldx%ld fysiek, dpi %u",
      was_gemaximaliseerd ? "SW_SHOWMAXIMIZED" : "SW_SHOWNORMAL",
      ::IsZoomed(venster) != FALSE ? 1 : 0, maat.left, maat.top, maat.right - maat.left,
      maat.bottom - maat.top, FlutterDesktopGetDpiForHWND(venster));
  return resultaat != FALSE;
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  vorige_voorgrond_ = klein_starten_ ? ::GetForegroundWindow() : nullptr;
  SetFocus(child_content_);
  // De focus haalt ook een nog onzichtbaar venster naar de voorgrond, en dan gaan je toetsen naar ons
  // terwijl je in een ander programma typt. Windows geeft een vers programma dat recht één keer: geven
  // we hem terug, dan maakt een tweede focus ons venster enkel nog binnen de app actief (19-12-2026
  // gemeten: zo'n 10 ms in plaats van een seconde). Weglaten kan de focus niet, want window_manager
  // vindt zijn venster met GetActiveWindow: dan sluit de app niet meer netjes af.
  if (vorige_voorgrond_ != nullptr && ::GetForegroundWindow() == window_handle_) {
    ::SetForegroundWindow(vorige_voorgrond_);
    SetFocus(child_content_);
  }
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
