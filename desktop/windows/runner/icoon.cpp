#include "icoon.h"

#include <windowsx.h>

#include <utility>

#include "resource.h"
#include "utils.h"

namespace {

constexpr wchar_t kKlasse[] = L"DebridMusicIcoon";
constexpr UINT kIcoonBericht = WM_APP + 0x52;
constexpr UINT kIcoonId = 1;
constexpr UINT_PTR kOpnieuwKlok = 1;
// Vlak na het aanmelden is de taakbalk er soms nog niet: een minuut lang elke vijf seconden opnieuw.
constexpr UINT kOpnieuwMs = 5000;
constexpr int kOpnieuwHoogstens = 12;

constexpr UINT kMenuOpenen = 1;
constexpr UINT kMenuAfsluiten = 2;
constexpr UINT kMenuMini = 3;

template <size_t N>
void Vul(wchar_t (&doel)[N], const std::wstring& bron) {
  wcsncpy_s(doel, N, bron.c_str(), _TRUNCATE);
}

}  // namespace

Icoon::Icoon(HWND hoofdvenster, std::function<void()> bij_openen, std::function<void()> bij_mini,
             std::function<void()> bij_afsluiten)
    : bij_openen_(std::move(bij_openen)), bij_mini_(std::move(bij_mini)), bij_afsluiten_(std::move(bij_afsluiten)) {
  const HINSTANCE programma = ::GetModuleHandleW(nullptr);
  WNDCLASSW klasse = {};
  klasse.lpfnWndProc = Proc;
  klasse.hInstance = programma;
  klasse.lpszClassName = kKlasse;
  ::RegisterClassW(&klasse);  // Bestaat hij al, dan is dat goed.
  taakbalk_nieuw_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  // Nooit getoond. Waarom het hoofdvenster de eigenaar is: zie icoon.h.
  venster_ = ::CreateWindowExW(WS_EX_TOOLWINDOW, kKlasse, L"", WS_POPUP, 0, 0, 0, 0, hoofdvenster, nullptr,
                               programma, this);
  beeld_ = static_cast<HICON>(::LoadImageW(programma, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
                                           ::GetSystemMetrics(SM_CXSMICON),
                                           ::GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR));
}

Icoon::~Icoon() {
  Weg();
  if (venster_ != nullptr) {
    ::SetWindowLongPtrW(venster_, GWLP_USERDATA, 0);
    ::DestroyWindow(venster_);
    venster_ = nullptr;
  }
  if (beeld_ != nullptr) {
    ::DestroyIcon(beeld_);
  }
}

NOTIFYICONDATAW Icoon::Gegevens() const {
  NOTIFYICONDATAW g = {};
  g.cbSize = sizeof(g);
  g.hWnd = venster_;
  g.uID = kIcoonId;
  return g;
}

bool Icoon::Zet() {
  if (venster_ == nullptr) {
    return false;
  }
  gewild_ = true;
  NOTIFYICONDATAW g = Gegevens();
  g.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  g.uCallbackMessage = kIcoonBericht;
  g.hIcon = beeld_;
  Vul(g.szTip, L"DebridMusic");
  // Eerst vragen of het er al staat: NIM_MODIFY lukt alleen dan. Ook als wij denken dat het weg is: "TaskbarCreated"
  // komt soms terwijl het er gewoon nog staat (een ander programma, of een toets, zendt het rond), en dan weigert
  // NIM_ADD. GEMETEN 21-12-2026 om 19:13: daarna dacht de app twee uur dat er geen icoontje was, en sloot het
  // kruisje echt.
  const bool eerder = staat_;
  if (::Shell_NotifyIconW(NIM_MODIFY, &g) != FALSE) {
    staat_ = true;
    ::KillTimer(venster_, kOpnieuwKlok);
    pogingen_ = 0;
    if (!eerder && bij_gezet_) {
      bij_gezet_();
    }
    return true;
  }
  staat_ = ::Shell_NotifyIconW(NIM_ADD, &g) != FALSE;
  if (staat_) {
    g.uVersion = NOTIFYICON_VERSION_4;
    ::Shell_NotifyIconW(NIM_SETVERSION, &g);
    ::KillTimer(venster_, kOpnieuwKlok);
    pogingen_ = 0;
    StartLogRegel("runner: icoontje bij de klok gezet%s", eerder ? " (het was weg)" : "");
    if (bij_gezet_) {
      bij_gezet_();
    }
  } else if (pogingen_ < kOpnieuwHoogstens) {
    if (pogingen_ == 0) {
      StartLogRegel("runner: icoontje bij de klok niet aangenomen (fout %lu), opnieuw over %u s",
                    ::GetLastError(), kOpnieuwMs / 1000u);
    }
    ++pogingen_;
    ::SetTimer(venster_, kOpnieuwKlok, kOpnieuwMs, nullptr);
  } else {
    ::KillTimer(venster_, kOpnieuwKlok);
  }
  return staat_;
}

void Icoon::Weg() {
  gewild_ = false;
  if (venster_ != nullptr) {
    ::KillTimer(venster_, kOpnieuwKlok);
  }
  if (!staat_) {
    return;
  }
  staat_ = false;
  NOTIFYICONDATAW g = Gegevens();
  ::Shell_NotifyIconW(NIM_DELETE, &g);
}

void Icoon::Meld(const std::wstring& titel, const std::wstring& tekst) {
  if (!staat_) {
    return;
  }
  NOTIFYICONDATAW g = Gegevens();
  g.uFlags = NIF_INFO | NIF_SHOWTIP;
  g.dwInfoFlags = NIIF_USER | NIIF_NOSOUND;
  g.hBalloonIcon = beeld_;
  Vul(g.szInfoTitle, titel);
  Vul(g.szInfo, tekst);
  ::Shell_NotifyIconW(NIM_MODIFY, &g);
}

void Icoon::Menu(int x, int y) {
  if (menu_open_) {
    return;
  }
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  ::AppendMenuW(menu, MF_STRING, kMenuOpenen, L"DebridMusic openen");
  ::AppendMenuW(menu, MF_STRING, kMenuMini, L"Mini-speler");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuAfsluiten, L"DebridMusic helemaal afsluiten");
  ::SetMenuDefaultItem(menu, kMenuOpenen, FALSE);
  menu_open_ = true;
  // Zonder voorgrond gaat het menu niet dicht als je ernaast klikt.
  ::SetForegroundWindow(venster_);
  const UINT kant = ::GetSystemMetrics(SM_MENUDROPALIGNMENT) != 0 ? TPM_RIGHTALIGN : TPM_LEFTALIGN;
  const BOOL keuze = ::TrackPopupMenuEx(menu, kant | TPM_BOTTOMALIGN | TPM_RIGHTBUTTON | TPM_RETURNCMD, x,
                                        y, venster_, nullptr);
  ::PostMessageW(venster_, WM_NULL, 0, 0);
  menu_open_ = false;
  ::DestroyMenu(menu);
  if (keuze == static_cast<BOOL>(kMenuOpenen) && bij_openen_) {
    bij_openen_();
  } else if (keuze == static_cast<BOOL>(kMenuMini) && bij_mini_) {
    bij_mini_();
  } else if (keuze == static_cast<BOOL>(kMenuAfsluiten) && bij_afsluiten_) {
    bij_afsluiten_();
  }
}

void Icoon::Bericht(UINT bericht) {
  if (taakbalk_nieuw_ == 0 || bericht != taakbalk_nieuw_ || !gewild_) {
    return;
  }
  // Niet aannemen dat het weg is: Zet kijkt het na.
  pogingen_ = 0;
  Zet();
}

LRESULT Icoon::Verwerk(UINT bericht, WPARAM wparam, LPARAM lparam) noexcept {
  switch (bericht) {
    case WM_NCDESTROY: {
      // Het hoofdvenster neemt bij het verdwijnen mee wat het bezit.
      const HWND weg = venster_;
      Weg();
      ::SetWindowLongPtrW(weg, GWLP_USERDATA, 0);
      venster_ = nullptr;
      return ::DefWindowProcW(weg, bericht, wparam, lparam);
    }
    case kIcoonBericht:
      // Versie 4: het soort staat onderaan in LPARAM, de plek in WPARAM.
      switch (LOWORD(lparam)) {
        case NIN_SELECT:
        case NIN_KEYSELECT:
        case NIN_BALLOONUSERCLICK:
          if (bij_openen_) {
            bij_openen_();
          }
          break;
        case WM_CONTEXTMENU:
          Menu(GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam));
          break;
        default:
          break;
      }
      return 0;
    case WM_TIMER:
      if (wparam == kOpnieuwKlok && gewild_ && !staat_) {
        Zet();
      }
      return 0;
    case WM_CLOSE:
      // Een installatie stuurt dit naar elk venster van de app; het hoofdvenster regelt het sluiten.
      return 0;
    default:
      return ::DefWindowProcW(venster_, bericht, wparam, lparam);
  }
}

LRESULT CALLBACK Icoon::Proc(HWND venster, UINT bericht, WPARAM wparam, LPARAM lparam) noexcept {
  if (bericht == WM_NCCREATE) {
    auto* begin = reinterpret_cast<CREATESTRUCTW*>(lparam);
    auto* zelf = static_cast<Icoon*>(begin->lpCreateParams);
    zelf->venster_ = venster;
    ::SetWindowLongPtrW(venster, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(zelf));
  } else if (auto* zelf = reinterpret_cast<Icoon*>(::GetWindowLongPtrW(venster, GWLP_USERDATA))) {
    return zelf->Verwerk(bericht, wparam, lparam);
  }
  return ::DefWindowProcW(venster, bericht, wparam, lparam);
}
