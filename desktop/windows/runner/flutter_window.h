#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "icoon.h"
#include "mediabediening.h"
#include "mini_kanaal.h"
#include "win32_window.h"

// Zo lang mag het sluiten duren voor het proces zichzelf hard stopt. Zie OnDestroy in
// flutter_window.cpp.
constexpr DWORD kSluitenHoogstensMs = 6000;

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
  void NaKleinStarten() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // De mediatoetsen en de knoppen in de taakbalk. Zie mediabediening.h.
  std::unique_ptr<Mediabediening> media_;

  // Wil het systeem dicht glas? Zie lib/systeem_glas.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> systeem_;

  // Het icoontje bij de klok, en zijn kanaal. Zie icoon.h en lib/icoon_bij_de_klok.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> icoon_kanaal_;
  std::unique_ptr<Icoon> icoon_;

  // De mini-speler: een klein los venster. Zie mini.h en lib/mini/mini_venster.dart.
  std::unique_ptr<MiniKanaal> mini_;

  // Moet het venster ECHT dicht: een installatie, Windows dat afsluit, Taakbeheer? Dat komt rechtstreeks
  // als WM_QUERYENDSESSION, WM_ENDSESSION of WM_CLOSE. Het kruisje, Alt+F4 en "Venster sluiten" in de
  // taakbalk zijn een verzoek (SC_CLOSE) en komen hier nooit: window_manager houdt ze eerder tegen.
  bool moet_dicht_ = false;

  // Is het venster verborgen (niet klein, maar echt weg)? Zie MessageHandler: dan tekent Flutter niet.
  bool verborgen_ = false;
  bool ooit_getoond_ = false;

  // Het kanaal "debridmusic/icoon" opzetten.
  void MaakIcoon();

  // Gestart met Windows en nog klein in de taakbalk, tot het icoontje bij de klok er staat (zie NaKleinStarten).
  bool wacht_op_icoon_ = false;
  void NaarDeKlokBijStart();

  // Is het opruimen al begonnen?
  //
  // Vanaf dat moment gaat er geen enkel vensterbericht meer naar Flutter. Het opruimen van de
  // Flutter-view laat Windows namelijk zelf nog berichten sturen -- WM_PARENTNOTIFY komt synchroon
  // uit de kernel terug naar dit venster -- en die kwamen terecht bij een controller die al aan het
  // verdwijnen was. De meting staat in flutter_window.cpp.
  bool tearing_down_ = false;

  // Wanneer dit venster gemaakt werd, en hoeveel regels het al over zichzelf in start.log schreef.
  // Zie LogVensterBericht in flutter_window.cpp.
  ULONGLONG gemaakt_op_ = 0;
  int logregels_ = 0;
  // Hoeveel schermwissels (WM_DISPLAYCHANGE) er al in start.log staan; die gelden de hele tijd.
  int schermregels_ = 0;
  // Haakt RivaTuner in deze app (1), niet (0), nog niet gekeken (-1); en wanneer het laatst (ms na
  // het maken). Zie LogVensterBericht.
  int rtss_ = -1;
  unsigned long long rtss_gekeken_ = 0;

  // Schrijft de berichten op die de vensterstand bepalen, alleen in de eerste dertig seconden; een
  // schermwissel altijd.
  void LogVensterBericht(UINT const message, WPARAM const wparam,
                         LPARAM const lparam);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
