#include "mini.h"

#include <dxgi.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>

using Microsoft::WRL::ComPtr;

namespace {
constexpr wchar_t kKlasse[] = L"DEBRIDMUSIC_MINI";
constexpr double kGraadPerTel = 40.0;  // Een ronde in negen tellen, zoals op de gsm.
constexpr double kUitloop = 1.4;       // Zo lang loopt de cd uit bij pauze.
constexpr int kSleepGrens = 4;
constexpr int kRand = 24;  // Van de rand van het scherm, de eerste keer.
constexpr UINT kMenuBericht = WM_APP + 1;
constexpr UINT_PTR kSchermKlok = 1;
constexpr UINT_PTR kKijkKlok = 2;

int Keer(int maat, double schaal) { return static_cast<int>(std::lround(maat * schaal)); }

// Zo dicht mogelijk bij waar het stond, maar helemaal op een scherm dat er is.
POINT OpScherm(POINT plek, int b, int h) {
  const RECT vak{plek.x, plek.y, plek.x + b, plek.y + h};
  MONITORINFO scherm{};
  scherm.cbSize = sizeof(scherm);
  if (!::GetMonitorInfoW(::MonitorFromRect(&vak, MONITOR_DEFAULTTONEAREST), &scherm)) {
    return plek;
  }
  const RECT& w = scherm.rcWork;
  return {std::max(w.left, std::min(plek.x, w.right - b)), std::max(w.top, std::min(plek.y, w.bottom - h))};
}
}  // namespace

Mini::Mini(HWND hoofdvenster, std::function<void(const Gebeurtenis&)> meld)
    : hoofdvenster_(hoofdvenster), meld_(std::move(meld)) {
  WNDCLASSEXW klasse{};
  klasse.cbSize = sizeof(klasse);
  klasse.lpfnWndProc = &Mini::Proc;
  klasse.hInstance = ::GetModuleHandleW(nullptr);
  klasse.lpszClassName = kKlasse;
  ::RegisterClassExW(&klasse);  // Een tweede keer mislukt, en dat is goed.
}

Mini::~Mini() {
  meld_ = nullptr;
  Sluit();
}

double Mini::schaal() const {
  const UINT dpi = venster_ != nullptr ? ::GetDpiForWindow(venster_) : 0;
  return dpi == 0 ? 1.0 : dpi / 96.0;
}

bool Mini::MaakToestel() {
  // Zonder videokaart (of met een stuurprogramma dat weigert) rekent Windows het zelf uit: het zijn een paar
  // kleine beelden per nummer.
  for (const D3D_DRIVER_TYPE soort : {D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP}) {
    LaatLos();
    ComPtr<IDXGIDevice> dxgi;
    if (SUCCEEDED(::D3D11CreateDevice(nullptr, soort, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                                      D3D11_SDK_VERSION, &d3d_, nullptr, &d3d_werk_)) &&
        SUCCEEDED(d3d_.As(&dxgi)) && SUCCEEDED(::DCompositionCreateDevice3(dxgi.Get(), IID_PPV_ARGS(&toestel_))) &&
        SUCCEEDED(toestel_->CreateTargetForHwnd(venster_, TRUE, &doel_)) &&
        SUCCEEDED(toestel_->CreateVisual(&stam_)) && SUCCEEDED(doel_->SetRoot(stam_.Get()))) {
      return true;
    }
  }
  LaatLos();
  return false;
}

void Mini::LaatLos() {
  lagen_.clear();
  stam_.Reset();
  doel_.Reset();
  if (toestel_) {
    toestel_->Commit();
  }
  toestel_.Reset();
  d3d_werk_.Reset();
  d3d_.Reset();
}

bool Mini::Open(std::optional<POINT> plek, int b, int h, bool boven) {
  if (venster_ != nullptr) {
    return true;
  }
  breed_ = b;
  hoog_ = h;
  if (!plek) {
    RECT werk{};
    ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &werk, 0);
    plek = POINT{werk.right - 1, werk.bottom - 1};
  }
  // Eerst op zijn plek, dan pas de maat: de schaal hoort bij het scherm waar het staat.
  if (::CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | WS_EX_TOOLWINDOW | (boven ? WS_EX_TOPMOST : 0), kKlasse,
                        L"DebridMusic mini-speler", WS_POPUP, plek->x, plek->y, 1, 1, hoofdvenster_, nullptr,
                        ::GetModuleHandleW(nullptr), this) == nullptr) {
    return false;
  }
  if (!MaakToestel()) {
    Sluit();
    return false;
  }
  const int breed = Keer(b, schaal()), hoog = Keer(h, schaal());
  RECT werk{};
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &werk, 0);
  const int rand = plek->x == werk.right - 1 && plek->y == werk.bottom - 1 ? Keer(kRand, schaal()) : 0;
  POINT past = OpScherm(*plek, breed, hoog);
  ::SetWindowPos(venster_, nullptr, past.x - rand, past.y - rand, breed, hoog, SWP_NOZORDER | SWP_NOACTIVATE);
  // Zolang het openstaat, ook bij pauze: of er iemand kijkt, en of de videokaart er nog is.
  ::SetTimer(venster_, kKijkKlok, 2000, nullptr);
  return true;
}

void Mini::Sluit() {
  if (venster_ == nullptr) {
    return;
  }
  LaatLos();
  const HWND weg = venster_;
  venster_ = nullptr;
  ::DestroyWindow(weg);
  draaier_ = -1;
  wil_draaien_ = rust_ = draait_ = loopt_uit_ = false;
  hoek_ = 0;
  muis_binnen_ = gedrukt_ = false;
  knop_ = druk_knop_ = -1;
  Meld("dicht");
}

void Mini::Maat(int b, int h) {
  if (venster_ == nullptr) {
    return;
  }
  breed_ = b;
  hoog_ = h;
  const int breed = Keer(b, schaal()), hoog = Keer(h, schaal());
  RECT nu{};
  ::GetWindowRect(venster_, &nu);
  // Groeien naar de kant waar plaats is: rechtsonder in de hoek blijft het in de hoek.
  MONITORINFO scherm{};
  scherm.cbSize = sizeof(scherm);
  ::GetMonitorInfoW(::MonitorFromWindow(venster_, MONITOR_DEFAULTTONEAREST), &scherm);
  const bool rechts = nu.left + nu.right > scherm.rcWork.left + scherm.rcWork.right;
  const bool onder = nu.top + nu.bottom > scherm.rcWork.top + scherm.rcWork.bottom;
  const POINT past = OpScherm({rechts ? nu.right - breed : nu.left, onder ? nu.bottom - hoog : nu.top}, breed, hoog);
  ::SetWindowRgn(venster_, nullptr, FALSE);
  ::SetWindowPos(venster_, nullptr, past.x, past.y, breed, hoog, SWP_NOZORDER | SWP_NOACTIVATE);
  Meld("plek", MAKELPARAM(past.x, past.y));
}

void Mini::SchermAnders() {
  // Windows verschuift de schermen in stappen; pas daarna kijken.
  if (venster_ != nullptr) {
    ::SetTimer(venster_, kSchermKlok, 1500, nullptr);
  }
}

void Mini::Boven(bool aan) {
  if (venster_ != nullptr) {
    ::SetWindowPos(venster_, aan ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  }
}

void Mini::Vorm(const std::vector<Vlak>& vlakken) {
  if (venster_ == nullptr) {
    return;
  }
  HRGN alles = nullptr;
  for (const Vlak& v : vlakken) {
    HRGN een = v.straal > 0
                   ? ::CreateRoundRectRgn(v.x, v.y, v.x + v.b + 1, v.y + v.h + 1, 2 * v.straal, 2 * v.straal)
                   : ::CreateRectRgn(v.x, v.y, v.x + v.b, v.y + v.h);
    if (alles == nullptr) {
      alles = een;
    } else {
      ::CombineRgn(alles, alles, een, RGN_OR);
      ::DeleteObject(een);
    }
  }
  ::SetWindowRgn(venster_, alles, FALSE);  // Windows is er nu de baas over.
}

void Mini::Knoppen(std::vector<Vlak> knoppen) {
  knoppen_ = std::move(knoppen);
  if (muis_binnen_ && !gedrukt_) {
    POINT nu{};
    ::GetCursorPos(&nu);
    ::ScreenToClient(venster_, &nu);
    knop_ = KnopOp(nu.x, nu.y);
  }
}

bool Mini::Laag(int z, int x, int y, int b, int h, const uint8_t* rgba, size_t bytes) {
  if (!toestel_ || b <= 0 || h <= 0 || (rgba != nullptr && bytes < static_cast<size_t>(b) * h * 4)) {
    return false;
  }
  const bool nieuw = lagen_.find(z) == lagen_.end();
  if (nieuw && rgba == nullptr) {
    return false;
  }
  Laagje& laag = lagen_[z];
  if (nieuw) {
    if (FAILED(toestel_->CreateVisual(&laag.buiten)) || FAILED(toestel_->CreateVisual(&laag.plek)) ||
        FAILED(toestel_->CreateVisual(&laag.beeld)) || FAILED(laag.plek->AddVisual(laag.beeld.Get(), TRUE, nullptr)) ||
        FAILED(laag.buiten->AddVisual(laag.plek.Get(), TRUE, nullptr))) {
      lagen_.erase(z);
      return false;
    }
    laag.beeld->SetBitmapInterpolationMode(DCOMPOSITION_BITMAP_INTERPOLATION_MODE_LINEAR);
    laag.beeld->SetBorderMode(DCOMPOSITION_BORDER_MODE_SOFT);
    laag.buiten->SetBorderMode(DCOMPOSITION_BORDER_MODE_SOFT);
  }
  bool gelukt = true;
  if (rgba != nullptr) {
    if (!laag.vlak || laag.b != b || laag.h != h) {
      laag.vlak.Reset();
      gelukt = SUCCEEDED(toestel_->CreateSurface(b, h, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_ALPHA_MODE_PREMULTIPLIED,
                                                 &laag.vlak)) &&
               SUCCEEDED(laag.beeld->SetContent(laag.vlak.Get()));
    }
    ComPtr<ID3D11Texture2D> doek;
    POINT hoek{};
    if (gelukt && SUCCEEDED(laag.vlak->BeginDraw(nullptr, IID_PPV_ARGS(&doek), &hoek))) {
      const D3D11_BOX vak = {static_cast<UINT>(hoek.x),     static_cast<UINT>(hoek.y),     0,
                             static_cast<UINT>(hoek.x + b), static_cast<UINT>(hoek.y + h), 1};
      d3d_werk_->UpdateSubresource(doek.Get(), 0, &vak, rgba, static_cast<UINT>(b) * 4, 0);
      doek.Reset();
      gelukt = SUCCEEDED(laag.vlak->EndDraw());
    } else {
      gelukt = false;
    }
  }
  const bool anders = nieuw || laag.b != b || laag.h != h;
  laag.x = x;
  laag.y = y;
  laag.b = b;
  laag.h = h;
  laag.plek->SetOffsetX(static_cast<float>(x));
  laag.plek->SetOffsetY(static_cast<float>(y));
  if (nieuw) {
    Volgorde();
  }
  if (anders) {
    ZetBreedte(laag, nullptr);
    if (z == draaier_) {
      ZetDraai();
    }
  }
  return gelukt;
}

void Mini::LaagWeg(int z) {
  if (lagen_.erase(z) > 0) {
    Volgorde();
  }
}

// De lagen opnieuw op elkaar, laagste eerst.
void Mini::Volgorde() {
  if (!stam_) {
    return;
  }
  stam_->RemoveAllVisuals();
  IDCompositionVisual* vorige = nullptr;
  for (auto& [z, laag] : lagen_) {
    stam_->AddVisual(laag.buiten.Get(), TRUE, vorige);
    vorige = laag.buiten.Get();
  }
}

// Zo breed als [loop] zegt (0 tot 1); zonder [loop] helemaal, of weg.
void Mini::ZetBreedte(Laagje& laag, IDCompositionAnimation* loop) {
  ComPtr<IDCompositionScaleTransform> maat;
  if (FAILED(toestel_->CreateScaleTransform(&maat))) {
    return;
  }
  maat->SetCenterX(laag.b / 2.0f);
  maat->SetCenterY(laag.h / 2.0f);
  if (loop != nullptr) {
    maat->SetScaleX(loop);
  } else {
    maat->SetScaleX(laag.zicht ? 1.0f : 0.0f);
  }
  laag.plek->SetTransform(maat.Get());
}

void Mini::Zicht(int z, bool aan) {
  const auto plek = lagen_.find(z);
  if (plek != lagen_.end() && plek->second.zicht != aan) {
    plek->second.zicht = aan;
    ZetBreedte(plek->second, nullptr);
  }
}

void Mini::Klem(int z, const std::optional<Vlak>& vak) {
  const auto plek = lagen_.find(z);
  if (plek == lagen_.end()) {
    return;
  }
  ComPtr<IDCompositionRectangleClip> klem;
  if (!vak || FAILED(toestel_->CreateRectangleClip(&klem))) {
    plek->second.buiten->SetClip(static_cast<IDCompositionClip*>(nullptr));
    return;
  }
  klem->SetLeft(static_cast<float>(vak->x));
  klem->SetTop(static_cast<float>(vak->y));
  klem->SetRight(static_cast<float>(vak->x + vak->b));
  klem->SetBottom(static_cast<float>(vak->y + vak->h));
  const float straal = static_cast<float>(vak->straal);
  klem->SetTopLeftRadiusX(straal);
  klem->SetTopLeftRadiusY(straal);
  klem->SetTopRightRadiusX(straal);
  klem->SetTopRightRadiusY(straal);
  klem->SetBottomLeftRadiusX(straal);
  klem->SetBottomLeftRadiusY(straal);
  klem->SetBottomRightRadiusX(straal);
  klem->SetBottomRightRadiusY(straal);
  plek->second.buiten->SetClip(klem.Get());
}

void Mini::Wissel(const std::vector<int>& weg, const std::vector<int>& komt, double tellen) {
  if (!toestel_) {
    return;
  }
  ComPtr<IDCompositionAnimation> dicht, open;
  if (tellen <= 0 || FAILED(toestel_->CreateAnimation(&dicht)) || FAILED(toestel_->CreateAnimation(&open))) {
    return;  // Dan zonder beweging: [Zicht] zette ze al goed.
  }
  // Zoals een schijf die om zijn as kantelt: cos, van plat naar op zijn kant en verder.
  const double half = tellen / 2;
  const float k = static_cast<float>(1.0 / (half * half));
  dicht->AddCubic(0.0, 1.0f, 0.0f, -k, 0.0f);
  dicht->End(half, 0.0f);
  open->AddCubic(0.0, 0.0f, 0.0f, 0.0f, 0.0f);
  open->AddCubic(half, 0.0f, static_cast<float>(2.0 / half), -k, 0.0f);
  open->End(tellen, 1.0f);
  const auto zet = [this](const std::vector<int>& lijst, bool zicht, IDCompositionAnimation* loop) {
    for (const int z : lijst) {
      if (const auto plek = lagen_.find(z); plek != lagen_.end()) {
        plek->second.zicht = zicht;
        ZetBreedte(plek->second, loop);
      }
    }
  };
  zet(weg, false, dicht.Get());
  zet(komt, true, open.Get());
}

void Mini::Schuif(int z, int dx, int dy, double tellen) {
  const auto plek = lagen_.find(z);
  if (plek == lagen_.end() || tellen <= 0) {
    return;
  }
  Laagje& laag = plek->second;
  // eind + d * (1 - t/T)^3: snel weg, zacht aankomen.
  const auto loop = [&](int eind, int d) {
    ComPtr<IDCompositionAnimation> l;
    if (SUCCEEDED(toestel_->CreateAnimation(&l))) {
      const double t = tellen;
      l->AddCubic(0.0, static_cast<float>(eind + d), static_cast<float>(-3 * d / t),
                  static_cast<float>(3 * d / (t * t)), static_cast<float>(-d / (t * t * t)));
      l->End(t, static_cast<float>(eind));
    }
    return l;
  };
  if (const auto l = loop(laag.x, dx); dx != 0 && l) {
    laag.plek->SetOffsetX(l.Get());
  }
  if (const auto l = loop(laag.y, dy); dy != 0 && l) {
    laag.plek->SetOffsetY(l.Get());
  }
}

void Mini::Draaier(int z) {
  if (z != draaier_) {
    draaier_ = z;
    ZetDraai();
  }
}

double Mini::Hoek() const {
  if (!draait_ && !loopt_uit_) {
    return hoek_;
  }
  const double t = static_cast<double>(::GetTickCount64() - sinds_) / 1000.0;
  if (draait_) {
    return std::fmod(hoek_ + kGraadPerTel * t, 360.0);
  }
  const double u = std::min(t, kUitloop);
  return std::fmod(hoek_ + kGraadPerTel * (u - u * u / (2 * kUitloop)), 360.0);
}

void Mini::Draai(bool aan) {
  if (venster_ == nullptr || aan == wil_draaien_) {
    return;
  }
  wil_draaien_ = aan;
  if (aan) {
    KijkRust();
  }
  Beweeg(aan && !rust_);
}

void Mini::Beweeg(bool aan) {
  if (aan == draait_) {
    return;
  }
  hoek_ = Hoek();
  sinds_ = ::GetTickCount64();
  loopt_uit_ = !aan;
  draait_ = aan;
  ZetDraai();
}

void Mini::KijkRust() {
  LASTINPUTINFO laatst = {sizeof(laatst), 0};
  const bool weg = ::GetLastInputInfo(&laatst) && ::GetTickCount() - laatst.dwTime > rust_na_;
  SYSTEM_POWER_STATUS stroom{};
  const bool besparing = ::GetSystemPowerStatus(&stroom) && (stroom.SystemStatusFlag & 1) != 0;
  if ((weg || besparing) != rust_) {
    rust_ = !rust_;
    Beweeg(wil_draaien_ && !rust_);
    if (toestel_) {
      toestel_->Commit();
    }
    Meld("rust", 0, rust_ ? 1 : 0);
  }
}

void Mini::KijkToestel() {
  // [Toon] merkt het ook, maar staat de muziek stil, dan wordt er niets getekend en bleef het venster leeg.
  if ((toestel_ && SUCCEEDED(d3d_->GetDeviceRemovedReason())) || ::GetTickCount64() < volgende_poging_) {
    return;
  }
  volgende_poging_ = ::GetTickCount64() + 30000;
  if (MaakToestel()) {
    Meld("opnieuw");
  }
}

void Mini::ZetDraai() {
  const auto plek = lagen_.find(draaier_);
  if (!toestel_ || plek == lagen_.end()) {
    return;
  }
  Laagje& laag = plek->second;
  ComPtr<IDCompositionRotateTransform> draai;
  if (FAILED(toestel_->CreateRotateTransform(&draai))) {
    return;
  }
  draai->SetCenterX(laag.b / 2.0f);
  draai->SetCenterY(laag.h / 2.0f);
  // Verder waar hij nu staat: een nieuw beeld van de cd mag geen sprong geven.
  const double nu = Hoek();
  const double rest = loopt_uit_ ? kUitloop - static_cast<double>(::GetTickCount64() - sinds_) / 1000.0 : 0;
  ComPtr<IDCompositionAnimation> loop;
  if ((draait_ || rest > .02) && SUCCEEDED(toestel_->CreateAnimation(&loop))) {
    if (draait_) {
      // Een ronde, en die steeds opnieuw: een hoek die maar doorgroeit wordt na een dag onnauwkeurig.
      const double ronde = 360.0 / kGraadPerTel;
      loop->AddCubic(0.0, static_cast<float>(nu), static_cast<float>(kGraadPerTel), 0.0f, 0.0f);
      loop->AddRepeat(ronde, ronde);
      hoek_ = nu;
      sinds_ = ::GetTickCount64();
    } else {
      const double snel = kGraadPerTel * rest / kUitloop;
      loop->AddCubic(0.0, static_cast<float>(nu), static_cast<float>(snel), static_cast<float>(-snel / (2 * rest)),
                     0.0f);
      loop->End(rest, static_cast<float>(nu + snel * rest / 2));
    }
    draai->SetAngle(loop.Get());
  } else {
    draai->SetAngle(static_cast<float>(nu));
  }
  laag.beeld->SetTransform(draai.Get());
}

bool Mini::Toon() {
  if (venster_ == nullptr) {
    return true;  // Intussen dicht: er is niets meer te tonen.
  }
  if (!toestel_ || FAILED(toestel_->Commit()) || FAILED(d3d_->GetDeviceRemovedReason())) {
    MaakToestel();
    return false;
  }
  if (!::IsWindowVisible(venster_)) {
    ::ShowWindow(venster_, SW_SHOWNOACTIVATE);
  }
  return true;
}

void Mini::Menu(int x, int y, std::vector<Keuze> keuzes) {
  if (venster_ == nullptr) {
    return;
  }
  // Niet meteen: een menu houdt vast tot je kiest, en deze vraag komt uit een bericht van Flutter.
  keuzes_ = std::move(keuzes);
  menu_plek_ = {x, y};
  ::PostMessageW(venster_, kMenuBericht, 0, 0);
}

void Mini::ToonMenu() {
  const std::function<HMENU(const std::vector<Keuze>&)> maak = [&maak](const std::vector<Keuze>& lijst) {
    HMENU menu = ::CreatePopupMenu();
    for (const Keuze& k : lijst) {
      if (!k.onder.empty()) {
        ::AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(maak(k.onder)), k.tekst.c_str());
      } else if (k.id == 0) {
        ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
      } else {
        ::AppendMenuW(menu, MF_STRING | (k.aan ? MF_CHECKED : 0), static_cast<UINT_PTR>(k.id), k.tekst.c_str());
      }
    }
    return menu;
  };
  HMENU menu = maak(keuzes_);
  POINT plek = menu_plek_;
  ::ClientToScreen(venster_, &plek);
  ::SetForegroundWindow(venster_);  // Anders sluit het menu niet als je ernaast klikt.
  const int keuze =
      static_cast<int>(::TrackPopupMenuEx(menu, TPM_RIGHTBUTTON | TPM_RETURNCMD, plek.x, plek.y, venster_, nullptr));
  ::DestroyMenu(menu);
  if (keuze != 0) {
    Meld("keuze", 0, keuze);
  }
}

int Mini::KnopOp(int x, int y) const {
  for (size_t i = 0; i < knoppen_.size(); ++i) {
    const Vlak& v = knoppen_[i];
    if (x >= v.x && y >= v.y && x < v.x + v.b && y < v.y + v.h) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

void Mini::Meld(const char* wat, LPARAM plek, int getal) {
  if (meld_) {
    meld_({wat, GET_X_LPARAM(plek), GET_Y_LPARAM(plek), getal});
  }
}

LRESULT CALLBACK Mini::Proc(HWND venster, UINT bericht, WPARAM wparam, LPARAM lparam) noexcept {
  if (bericht == WM_NCCREATE) {
    auto* zelf = static_cast<Mini*>(reinterpret_cast<CREATESTRUCTW*>(lparam)->lpCreateParams);
    ::SetWindowLongPtrW(venster, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(zelf));
    zelf->venster_ = venster;
  }
  auto* zelf = reinterpret_cast<Mini*>(::GetWindowLongPtrW(venster, GWLP_USERDATA));
  if (zelf == nullptr || zelf->venster_ != venster) {
    return ::DefWindowProcW(venster, bericht, wparam, lparam);
  }
  return zelf->Verwerk(bericht, wparam, lparam);
}

LRESULT Mini::Verwerk(UINT bericht, WPARAM wparam, LPARAM lparam) noexcept {
  const HWND venster = venster_;
  switch (bericht) {
    case WM_CLOSE:
      // Een installatie stuurt dit naar elk venster van de app: het hoofdvenster regelt dat, en dit gaat mee. Sluiten
      // zou onthouden worden, en dan kwam het na de update niet terug.
      return 0;
    case WM_SYSCOMMAND:
      if ((wparam & 0xFFF0) == SC_CLOSE) {  // Alt+F4.
        Sluit();
        return 0;
      }
      break;
    case WM_NCDESTROY:
      // Het hoofdvenster ging weg en nam dit mee.
      LaatLos();
      venster_ = nullptr;
      return ::DefWindowProcW(venster, bericht, wparam, lparam);
    case WM_SHOWWINDOW:
      // Gaat het hoofdvenster klein, dan verbergt Windows alles wat eraan hangt -- via dit bericht, en alleen
      // als je het doorgeeft. De mini-speler blijft juist staan.
      if (lparam == SW_PARENTCLOSING || lparam == SW_PARENTOPENING) {
        return 0;
      }
      break;
    case WM_SETCURSOR:
      ::SetCursor(::LoadCursorW(nullptr, knop_ >= 0 ? IDC_HAND : IDC_ARROW));
      return TRUE;
    case WM_MOUSEMOVE: {
      const int x = GET_X_LPARAM(lparam), y = GET_Y_LPARAM(lparam);
      if (!muis_binnen_) {
        muis_binnen_ = true;
        TRACKMOUSEEVENT volg = {sizeof(volg), TME_LEAVE, venster, 0};
        ::TrackMouseEvent(&volg);
        Meld("binnen", lparam);
      }
      if (gedrukt_ && druk_knop_ < 0) {
        if (std::abs(x - druk_plek_.x) > kSleepGrens || std::abs(y - druk_plek_.y) > kSleepGrens) {
          // Vanaf hier sleept Windows zelf: ook over schermen heen, en met zijn eigen regels.
          gedrukt_ = false;
          ::ReleaseCapture();
          ::SendMessageW(venster, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        }
        return 0;
      }
      if (gedrukt_) {
        Meld("sleep", lparam, druk_knop_);
        return 0;
      }
      const int knop = KnopOp(x, y);
      if (knop != knop_) {
        knop_ = knop;
        Meld("op", lparam, knop);
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      muis_binnen_ = false;
      knop_ = -1;
      Meld("buiten");
      return 0;
    case WM_LBUTTONDOWN:
      gedrukt_ = true;
      druk_plek_ = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      druk_knop_ = KnopOp(druk_plek_.x, druk_plek_.y);
      ::SetCapture(venster);
      if (druk_knop_ >= 0) {
        Meld("druk", lparam, druk_knop_);
      }
      return 0;
    case WM_LBUTTONUP:
      if (gedrukt_) {
        gedrukt_ = false;
        ::ReleaseCapture();
        if (druk_knop_ >= 0) {
          Meld("tik", lparam, druk_knop_);
        }
      }
      return 0;
    case WM_CAPTURECHANGED:
      if (gedrukt_) {
        gedrukt_ = false;
        Meld("los");
      }
      return 0;
    case WM_CONTEXTMENU: {
      POINT plek{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      ::ScreenToClient(venster, &plek);
      Meld("menu", MAKELPARAM(plek.x, plek.y));
      return 0;
    }
    case kMenuBericht:
      ToonMenu();
      return 0;
    case WM_MOUSEWHEEL: {
      POINT plek{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      ::ScreenToClient(venster, &plek);
      Meld("wiel", MAKELPARAM(plek.x, plek.y), GET_WHEEL_DELTA_WPARAM(wparam));
      return 0;
    }
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;  // Een klik op pauze haalt je niet uit wat je aan het typen was.
    case WM_DPICHANGED: {
      // Op een scherm met een andere schaal gesleept: even groot voor het oog.
      const auto* r = reinterpret_cast<const RECT*>(lparam);
      const double s = LOWORD(wparam) / 96.0;
      ::SetWindowRgn(venster, nullptr, FALSE);
      ::SetWindowPos(venster, nullptr, r->left, r->top, Keer(breed_, s), Keer(hoog_, s),
                     SWP_NOZORDER | SWP_NOACTIVATE);
      Meld("plek", MAKELPARAM(r->left, r->top));
      return 0;
    }
    case WM_EXITSIZEMOVE: {
      RECT r{};
      ::GetWindowRect(venster, &r);
      Meld("plek", MAKELPARAM(r.left, r.top));
      return 0;
    }
    case WM_TIMER:
      if (wparam == kSchermKlok) {
        ::KillTimer(venster, kSchermKlok);
        RECT r{};
        ::GetWindowRect(venster, &r);
        const POINT past = OpScherm({r.left, r.top}, r.right - r.left, r.bottom - r.top);
        if (past.x != r.left || past.y != r.top) {
          ::SetWindowPos(venster, nullptr, past.x, past.y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        }
        Meld("plek", MAKELPARAM(past.x, past.y));
        return 0;
      }
      if (wparam == kKijkKlok) {
        KijkRust();
        KijkToestel();
        return 0;
      }
      break;
    default:
      break;
  }
  return ::DefWindowProcW(venster, bericht, wparam, lparam);
}
