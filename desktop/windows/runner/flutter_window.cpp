#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

std::wstring Breed(const std::string& tekst) {
  if (tekst.empty()) {
    return std::wstring();
  }
  const int bytes = static_cast<int>(tekst.size());
  const int lengte = ::MultiByteToWideChar(CP_UTF8, 0, tekst.data(), bytes, nullptr, 0);
  std::wstring uit(static_cast<size_t>(lengte), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, tekst.data(), bytes, uit.data(), lengte);
  return uit;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {
  // In de constructor en niet in OnCreate: CreateWindow stuurt zijn eerste WM_SIZE al vóór
  // OnCreate, en ook die hoort op de tijdlijn.
  gemaakt_op_ = ::GetTickCount64();
}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  // Terug op nee, en dat moet hier. `Win32Window::Create` begint met `Destroy()`, en dat roept
  // OnDestroy aan nog vóór er een venster bestaat -- de vlag stond dus vanaf het eerste bericht op
  // ja. Sinds 19-08-2026 (de crashreparatie hieronder) bereikte daardoor geen enkel bericht nog de
  // plug-ins of de mediabediening: geen `onWindowClose` (afmelden bij Soulseek), geen
  // maximaliseren in de knoppen, geen levenscyclus van de engine, en de mediatoetsen kwamen wel
  // binnen maar gingen nergens heen. Gevonden op 17-10-2026 met een debugger op de proef: de
  // vensterprocedure kreeg het mediabericht, `Bericht` werd nooit aangeroepen.
  tearing_down_ = false;
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  media_ = std::make_unique<Mediabediening>(GetHandle(), flutter_controller_->engine()->messenger());
  // Wil het systeem dicht glas? "Transparantie-effecten" uit (Instellingen > Persoonlijke instellingen
  // > Kleuren), of de batterijbesparing aan. Zie lib/systeem_glas.dart.
  systeem_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "debridmusic/systeem",
      &flutter::StandardMethodCodec::GetInstance());
  systeem_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& oproep,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> antwoord) {
        if (oproep.method_name() != "dichtGlas") {
          antwoord->NotImplemented();
          return;
        }
        DWORD waarde = 1;
        DWORD grootte = sizeof(waarde);
        const bool gelezen =
            ::RegGetValueW(HKEY_CURRENT_USER,
                           L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                           L"EnableTransparency", RRF_RT_REG_DWORD, nullptr, &waarde,
                           &grootte) == ERROR_SUCCESS;
        const bool geenTransparantie = gelezen && waarde == 0;
        SYSTEM_POWER_STATUS stroom{};
        const bool besparing =
            ::GetSystemPowerStatus(&stroom) && (stroom.SystemStatusFlag & 1) != 0;
        antwoord->Success(flutter::EncodableValue(geenTransparantie || besparing));
      });
  MaakIcoon();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// Het icoontje bij de klok (Saber, 20-12-2026). De keuzes staan in lib/icoon_bij_de_klok.dart; hier
// alleen wat Windows zelf moet doen. Het icoontje komt er pas als Dart erom vraagt.
void FlutterWindow::MaakIcoon() {
  icoon_kanaal_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "debridmusic/icoon",
      &flutter::StandardMethodCodec::GetInstance());
  const auto zeg = [this](const char* wat) {
    if (!tearing_down_ && icoon_kanaal_) {
      icoon_kanaal_->InvokeMethod(wat, nullptr);
    }
  };
  icoon_ = std::make_unique<Icoon>(
      GetHandle(), [zeg]() { zeg("openen"); }, [zeg]() { zeg("afsluiten"); });
  icoon_->BijGezet([this]() {
    if (wacht_op_icoon_) {
      NaarDeKlokBijStart();
    }
  });
  icoon_kanaal_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& oproep,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> antwoord) {
        const std::string& wat = oproep.method_name();
        if (wat == "zet") {
          antwoord->Success(flutter::EncodableValue(icoon_ && icoon_->Zet()));
        } else if (wat == "magVerbergen") {
          antwoord->Success(flutter::EncodableValue(!moet_dicht_ && icoon_ && icoon_->Zet()));
        } else if (wat == "weg") {
          if (icoon_) {
            icoon_->Weg();
          }
          antwoord->Success();
        } else if (wat == "meld") {
          const auto* velden = std::get_if<flutter::EncodableMap>(oproep.arguments());
          if (icoon_ && velden != nullptr) {
            const auto lees = [velden](const char* naam) {
              const auto plek = velden->find(flutter::EncodableValue(naam));
              const auto* tekst =
                  plek == velden->end() ? nullptr : std::get_if<std::string>(&plek->second);
              return tekst == nullptr ? std::wstring() : Breed(*tekst);
            };
            icoon_->Meld(lees("titel"), lees("tekst"));
          }
          antwoord->Success();
        } else if (wat == "ruimOp") {
          // Niemand kijkt: geef Windows terug wat stilligt. Wat de app weer nodig heeft, komt vanzelf
          // terug; het wordt nergens weggegooid.
          HEAP_OPTIMIZE_RESOURCES_INFORMATION hoop = {HEAP_OPTIMIZE_RESOURCES_CURRENT_VERSION, 0};
          ::HeapSetInformation(nullptr, HeapOptimizeResources, &hoop, sizeof(hoop));
          antwoord->Success(flutter::EncodableValue(
              ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                                         static_cast<SIZE_T>(-1)) != FALSE));
        } else {
          antwoord->NotImplemented();
        }
      });
}

// Wat Windows met het venster doet, op dezelfde tijdlijn als de pogingen aan de Dart-kant.
//
// Op 04-10-2026 opende het venster na een update klein -- herstelmaat, midden op het scherm -- en na
// een gewone start niet. Main.dart vraagt na het eerste beeld om te maximaliseren en controleert
// dat, maar of het venster daarna nog terugsprong, en door wie, was nergens te zien. Hier staat het:
// elke maatverandering met haar soort, wie er om maximaliseren of herstellen vroeg, wanneer het
// venster getoond werd en of het actief werd. Alleen de eerste dertig seconden, en hooguit zestig
// regels, zodat slepen aan de rand het logboek niet volschrijft.
void FlutterWindow::LogVensterBericht(UINT const message, WPARAM const wparam,
                                      LPARAM const lparam) {
  const unsigned long long na =
      static_cast<unsigned long long>(::GetTickCount64() - gemaakt_op_);
  // Haakt RivaTuner in deze app? Op 05-12-2026 hing de tekendraad twee keer in RTSSHooks64 ->
  // dxgi -> NVIDIA na het wegvallen van het scherm, en ook een nieuwe start bevroor meteen; met
  // RivaTuner dicht tekende hij gewoon. Vanaf 3 s, daarna elke 10 s gekeken (RivaTuner kan later
  // starten), en alleen opgeschreven als het verandert.
  if (na >= 3000ull && (rtss_ < 0 || na - rtss_gekeken_ >= 10000ull)) {
    rtss_gekeken_ = na;
    const int nu = ::GetModuleHandleW(L"RTSSHooks64.dll") != nullptr ? 1 : 0;
    if (nu != rtss_) {
      rtss_ = nu;
      StartLogRegel("runner: RivaTuner %s (+%llu s na het maken)",
                    nu ? "haakt in deze app (RTSSHooks64.dll geladen)" : "haakt niet in deze app",
                    na / 1000ull);
    }
  }
  // Een scherm dat wegvalt of terugkomt: de HELE tijd, niet alleen de eerste dertig seconden. Op
  // 05-12-2026 bevroor het beeld een minuut nadat het enige scherm (DisplayPort) van de bus viel, en
  // wanneer het terugkwam stond nergens (zie lib/herstart.dart). Hooguit tweehonderd per start.
  if (message == WM_DISPLAYCHANGE) {
    if (schermregels_ < 200) {
      ++schermregels_;
      StartLogRegel("runner: WM_DISPLAYCHANGE %ux%u, %u bpp (+%llu s na het maken)",
                    static_cast<unsigned>(LOWORD(lparam)),
                    static_cast<unsigned>(HIWORD(lparam)),
                    static_cast<unsigned>(wparam), na / 1000ull);
    }
    return;
  }
  if (logregels_ >= 60 || na > 30000ull) {
    return;
  }
  switch (message) {
    case WM_SIZE: {
      const int soort = static_cast<int>(wparam);
      const char* naam = soort == SIZE_MAXIMIZED   ? "gemaximaliseerd"
                         : soort == SIZE_MINIMIZED ? "geminimaliseerd"
                         : soort == SIZE_RESTORED  ? "normaal"
                                                   : "anders";
      StartLogRegel("runner: WM_SIZE %s %ux%u (+%llu ms na het maken)", naam,
                    static_cast<unsigned>(LOWORD(lparam)),
                    static_cast<unsigned>(HIWORD(lparam)), na);
      break;
    }
    case WM_SHOWWINDOW:
      StartLogRegel("runner: WM_SHOWWINDOW %s (+%llu ms)",
                    wparam != 0u ? "tonen" : "verbergen", na);
      break;
    case WM_SYSCOMMAND: {
      const int opdracht = static_cast<int>(wparam & 0xFFF0u);
      const char* naam = opdracht == SC_MAXIMIZE   ? "SC_MAXIMIZE"
                         : opdracht == SC_RESTORE  ? "SC_RESTORE"
                         : opdracht == SC_MINIMIZE ? "SC_MINIMIZE"
                                                   : nullptr;
      if (naam == nullptr) {
        return;
      }
      StartLogRegel("runner: WM_SYSCOMMAND %s (+%llu ms)", naam, na);
      break;
    }
    case WM_ACTIVATE:
      StartLogRegel("runner: WM_ACTIVATE %s (+%llu ms)",
                    LOWORD(wparam) == WA_INACTIVE ? "inactief" : "actief", na);
      break;
    case WM_DPICHANGED:
      StartLogRegel("runner: WM_DPICHANGED naar %u dpi (+%llu ms)",
                    static_cast<unsigned>(HIWORD(wparam)), na);
      break;
    default:
      return;
  }
  ++logregels_;
}

// GESTART MET WINDOWS: ALLEEN HET ICOONTJE BIJ DE KLOK (Saber, 21-12-2026, op "bij het opstarten met Windows enkel
// het icoontje, in plaats van klein in de taakbalk?": "Ja"). Win32Window::Show zette het venster na het eerste beeld
// klein in de taakbalk; hier gaat het daaruit, zoals bij het kruisje. Eerst klein en dan verborgen, en niet meteen
// verborgen: zo is het tekenvlak 0x0, hoort Dart dat het venster weg is (de achtergrondrust), en opent de eerste klik
// op het icoontje het groot (WPF_RESTORETOMAXIMIZED).
//
// Zonder icoontje geen verbergen, net als bij het kruisje: er zou geen weg terug zijn. Vlak na het aanmelden is de
// taakbalk er soms nog niet; dan blijft het venster klein in de taakbalk tot Windows het icoontje aanneemt
// (Icoon::BijGezet). Opende je het intussen, dan blijft het open. Een pc die zelf geen bron is, zet geen icoontje
// (lib/icoon_bij_de_klok.dart) en blijft dus klein in de taakbalk.
void FlutterWindow::NaKleinStarten() {
  if (icoon_ && icoon_->Staat()) {
    NaarDeKlokBijStart();
    return;
  }
  wacht_op_icoon_ = true;
  StartLogRegel("runner: gestart met Windows, het icoontje staat nog niet bij de klok: tot dan klein in de taakbalk");
}

void FlutterWindow::NaarDeKlokBijStart() {
  wacht_op_icoon_ = false;
  const HWND venster = GetHandle();
  if (tearing_down_ || moet_dicht_ || venster == nullptr || ::IsIconic(venster) == FALSE ||
      ::IsWindowVisible(venster) == FALSE) {
    return;
  }
  ::ShowWindow(venster, SW_HIDE);
  StartLogRegel("runner: gestart met Windows: alleen het icoontje bij de klok, uit de taakbalk=%d",
                ::IsWindowVisible(venster) == FALSE ? 1 : 0);
}

void FlutterWindow::OnDestroy() {
  // DE WAAKHOND VAN HET SLUITEN (05-12-2026). Het kruisje liet de app eeuwig hangen: de controller
  // weggooien (`FlutterDesktopViewControllerDestroy`) wacht op een slot van de tekendraad, en die
  // hing in het afgeven van het beeld in het stuurprogramma (RTSSHooks64 -> dxgi -> d3d11 ->
  // nvwgf2umx -> WaitForSingleObject). Gemeten met een debugger om 09:38: hoofddraad in Destroy,
  // tekendraad in Present, en omdat de hoofddraad ook de Dart-draad is, stond alles stil -- geen
  // hartslag, geen verzoeken, 452 verbindingen in de wachtrij. Alleen Taakbeheer hielp.
  //
  // Dus: komt het proces niet binnen [kSluitenHoogstensMs] aan zijn gewone einde (TerminateProcess
  // in main.cpp, na de berichtenlus), dan stopt deze draad het zelf. Alleen met een controller:
  // `Win32Window::Create` roept OnDestroy ook aan vóór er iets bestaat. Alles wat te bewaren viel,
  // deed `_NetjesAfsluiten` al vóór `destroy()`.
  if (flutter_controller_) {
    ::CloseHandle(::CreateThread(
        nullptr, 0,
        [](LPVOID) -> DWORD {
          ::Sleep(kSluitenHoogstensMs);
          StartLogRegel("runner: sluiten hangt na %lu ms (de tekendraad zit vast) -- proces hard gestopt",
                        static_cast<unsigned long>(kSluitenHoogstensMs));
          ::TerminateProcess(::GetCurrentProcess(), 0);
          return 0;
        },
        nullptr, 0, nullptr));
  }
  // Eerst de vlag, dan pas opruimen: het opruimen zelf brengt ons hieronder terug.
  tearing_down_ = true;
  // Vóór de controller: de mediabediening praat over zijn kanaal met de engine.
  media_ = nullptr;
  // Het icoontje weg vóór het venster: anders blijft het bij de klok staan tot je er met de muis over gaat.
  icoon_ = nullptr;
  if (icoon_kanaal_) {
    icoon_kanaal_->SetMethodCallHandler(nullptr);
    icoon_kanaal_ = nullptr;
  }
  if (systeem_) {
    systeem_->SetMethodCallHandler(nullptr);
    systeem_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Alleen kijken, vóór alles hieronder: sommige van deze berichten worden verderop beantwoord en
  // komen dan nooit verder. Zie LogVensterBericht.
  LogVensterBericht(message, wparam, lparam);

  // Een verplicht einde onthouden, zodat Dart het venster dan niet naar de klok verbergt (zie MaakIcoon).
  if (message == WM_CLOSE || message == WM_QUERYENDSESSION) {
    if (!moet_dicht_) {
      StartLogRegel("runner: het venster moet dicht (%s)",
                    message == WM_CLOSE ? "WM_CLOSE" : "WM_QUERYENDSESSION");
    }
    moet_dicht_ = true;
  } else if (message == WM_ENDSESSION) {
    moet_dicht_ = wparam != 0u;
  }
  if (!tearing_down_ && icoon_) {
    icoon_->Bericht(message);
  }
  // Opende je het venster terwijl het nog op het icoontje wachtte, dan blijft het open (zie NaKleinStarten).
  if (wacht_op_icoon_ && message == WM_SIZE && wparam != SIZE_MINIMIZED) {
    wacht_op_icoon_ = false;
  }

  // VERBORGEN IS OOK NIET TEKENEN (20-12-2026). Flutter vindt zijn tekenvlak zichtbaar zolang het een maat
  // heeft (flutter_window.cc, WM_SIZE). Bij minimaliseren wordt het 0x0 en stopt het tekenen; bij verbergen
  // bleef het even groot, en tekende de app onzichtbaar door. Gemeten in een proefapp met een animatie: 75
  // beelden per seconde. Daarom hier hetzelfde als bij minimaliseren: maat nul, en bij het tonen terug.
  //
  // Gekeken of het venster echt zichtbaar is, en niet naar WM_SHOWWINDOW: wie een klein én verborgen venster
  // herstelt, krijgt dat bericht niet, en dan bleef het vlak nul (leeg venster, nagespeeld). Vóór de eerste
  // keer tonen blijft de maat staan: Flutter moet dan zijn eerste beeld nog tekenen.
  if (!tearing_down_ && flutter_controller_ && (message == WM_WINDOWPOSCHANGED || message == WM_SIZE)) {
    const bool zichtbaar = ::IsWindowVisible(hwnd) != FALSE;
    ooit_getoond_ = ooit_getoond_ || zichtbaar;
    if (ooit_getoond_ && zichtbaar == verborgen_) {
      verborgen_ = !zichtbaar;
      const RECT vlak = verborgen_ ? RECT{} : GetClientArea();
      ::MoveWindow(flutter_controller_->view()->GetNativeWindow(), 0, 0, vlak.right - vlak.left,
                   vlak.bottom - vlak.top, TRUE);
    }
    if (message == WM_SIZE && verborgen_) {
      // Het scherm valt weg of komt terug: het venster krijgt een andere maat, maar blijft verborgen.
      return 0;
    }
  }

  // GEEN Windows-titelbalk. Hier, en niet meer via het pakket.
  //
  // De app tekent zijn eigen knoppen in de bovenbalk, en er hoort dus geen tweede set boven te
  // staan. Dat werd tot nu toe aan `window_manager` gevraagd -- `titleBarStyle: hidden`, bij het
  // maken van het venster en later nog eens na het maximaliseren -- en het gebeurde gewoon niet.
  // Gemeten op 22-08-2026, op een venster dat NIET gemaximaliseerd was: de balk stond er, met twee
  // sets vensterknoppen onder elkaar. Dat het ook zonder maximaliseren misgaat sluit die weg uit.
  //
  // Er is geen manier om aan dat pakket terug te vragen of de balk werkelijk verborgen is, dus
  // "nog een keer vragen" is niet te controleren. Hier wél: dit is onze eigen vensterprocedure,
  // hij staat in dit bestand, en de Windows-bouw compileert hem.
  //
  // **Hoe het werkt.** Windows vraagt met WM_NCCALCSIZE hoeveel van het venster CLIËNTgebied is.
  // We laten hem eerst normaal rekenen en zetten dan alleen de BOVENkant terug op de vensterrand.
  // Daarmee wordt de strook waar de titelbalk stond gewoon app, en tekent Windows hem niet meer.
  //
  // Links, rechts en onder blijven met opzet niet-cliëntgebied: dat zijn de sleepranden. Zou je die
  // ook opeisen, dan is het venster niet meer te vergroten aan de randen en verliest het zijn
  // schaduw en het vastklikken tegen de schermrand. De bovenrand is de enige die dit kost -- daar
  // ligt nu de bovenbalk van de app, en die sleept het venster (DragToMoveArea) in plaats van het
  // te vergroten.
  //
  // Gemaximaliseerd maakt Windows het venster juist GROTER dan het scherm, precies met de
  // framedikte eromheen. Zonder die inzet terug te geven zou de bovenrand van de app buiten beeld
  // vallen -- de knoppen zouden er half af zijn.
  //
  // Vóór de doorgifte aan de plug-ins, en dat is nodig: geeft `window_manager` zelf een antwoord op
  // dit bericht, dan komt de regel hieronder er nooit aan toe en verandert er niets.
  // `!= 0u` en niet `== TRUE`: WPARAM is een 64-bits ONgetekend getal en TRUE is een getekende int.
  // Die vergelijking geeft C4389, en deze bouw draait met /W4 /WX — daar is een waarschuwing een
  // fout. Zie `windows/CMakeLists.txt`.
  if (message == WM_NCCALCSIZE && wparam != 0u) {
    NCCALCSIZE_PARAMS* maten = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
    const LONG boven = maten->rgrc[0].top;
    const LRESULT standaard = DefWindowProc(hwnd, message, wparam, lparam);
    if (standaard != 0) {
      return standaard;
    }
    maten->rgrc[0].top = boven;
    if (IsZoomed(hwnd)) {
      maten->rgrc[0].top +=
          GetSystemMetrics(SM_CYSIZEFRAME) + GetSystemMetrics(SM_CXPADDEDBORDER);
    }
    return 0;
  }

  // ELKE keer dat deze app afsloot, crashte hij. Gemeten, niet vermoed.
  //
  // Vier crashdumps van 15 t/m 18-08 plus een naspeling op 19-08 om 06:24 wijzen allemaal naar
  // dezelfde instructie: `flutter_windows.dll+0x1cda0`, `mov rax,[rcx+10h]`, met rcx = 0 — een
  // leesfout op adres 0x10. De stack eronder is elke keer dezelfde:
  //
  //     flutter_windows!FlutterDesktopViewControllerHandleTopLevelWindowProc+0x32
  //     debridmusic!FlutterWindow::MessageHandler            <- deze regels
  //     user32!UserCallWinProcCheckWow
  //     user32!_fnDWORD                                      <- door de kernel bezorgd
  //
  // En het bericht dat het afvuurt is 0x210, WM_PARENTNOTIFY: dat stuurt Windows naar het
  // hoofdvenster zodra een KINDvenster verdwijnt. Bij het afsluiten is dat precies de Flutter-view.
  // Het bericht komt synchroon terug terwijl de controller aan het verdwijnen is, en dan geeft de
  // regel hieronder hem door aan iets wat er niet meer is.
  //
  // De `if (flutter_controller_)` die hier stond dekt dat niet: hij is niet leeg, hij is stervende.
  // Vandaar een vlag die vanaf het eerste opruimmoment ALLES tegenhoudt.
  //
  // Waarom dit zeven keer "willekeurig" leek: er is niets mis vóór de crash, dus in de logboeken
  // staat niets, en het gebeurt op het moment dat je de app toch al wegklikt.
  // De mediatoetsen (van de draad van Windows doorgegeven) en de knoppen in de taakbalk.
  if (!tearing_down_ && media_ && media_->Bericht(message, wparam, lparam)) {
    return 0;
  }

  if (!tearing_down_ && flutter_controller_) {
    // Give Flutter, including plugins, an opportunity to handle window messages.
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      // Deze stond ONgeschermd: een lettertypewissel tijdens of na het opruimen liep hier zo een
      // lege controller in. Dezelfde fout als hierboven, alleen zeldzamer.
      if (!tearing_down_ && flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
