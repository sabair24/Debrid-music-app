#ifndef RUNNER_ICOON_H_
#define RUNNER_ICOON_H_

// Het icoontje bij de klok (Saber, 20-12-2026). Hij vroeg of DebridMusic "als soort server" werkt, zoals
// Roon Server: het kruisje sloot tot nu toe ook de server, en dan vonden gsm, tv en speakers niets meer.
// Nu verbergt het kruisje het venster en blijft de app draaien; dit icoontje is de weg terug, en de plek
// "waar ik wel echt alles kan sluiten".
//
// **Een eigen, onzichtbaar venster.** Windows bezorgt de klikken bij een venster. Niet het hoofdvenster:
// een menu bij de klok hoort bij een venster op de voorgrond, en dan zou Flutter denken dat je de app opent.
//
// **Met het hoofdvenster als eigenaar**, en dat moet. Flutter vraagt bij WM_CLOSE alleen om netjes af te
// sluiten als het het LAATSTE losse venster van de app is (windows_lifecycle_manager.cc, `GetParent` leeg).
// Een tweede los venster zou dat stil uitzetten: dan stopt een update de app zonder afmelden bij Soulseek.
//
// De prijs: na een herstart van Verkenner is elk icoontje weg tot je het opnieuw zet, en het rondzendbericht
// daarover ("TaskbarCreated") komt alleen bij losse vensters aan. Het hoofdvenster geeft het door: [Bericht].
//
// Alleen Windows zelf, geen Flutter: zo is dit los te bouwen en te toetsen.

#include <windows.h>

#include <shellapi.h>

#include <functional>
#include <string>
#include <utility>

class Icoon {
 public:
  Icoon(HWND hoofdvenster, std::function<void()> bij_openen, std::function<void()> bij_mini,
        std::function<void()> bij_afsluiten);
  ~Icoon();

  Icoon(const Icoon&) = delete;
  Icoon& operator=(const Icoon&) = delete;

  // Zet het icoontje, of kijk of het er nog staat. Nee: Windows nam het niet aan, en dan mag het
  // venster niet weg — er zou geen weg terug zijn. Het probeert het daarna zelf nog een tijd.
  bool Zet();

  // Elk bericht van het hoofdvenster: begon Verkenner opnieuw, dan komt het icoontje terug.
  void Bericht(UINT bericht);

  // Haal het weg. Een proces dat hard stopt laat het anders staan tot je er met de muis over gaat.
  void Weg();

  // Een berichtje van Windows bij het icoontje.
  void Meld(const std::wstring& titel, const std::wstring& tekst);

  // Staat het bij de klok? Alleen wat Windows aannam telt.
  bool Staat() const { return staat_; }

  // Elke keer dat Windows het icoontje aanneemt, ook na opnieuw proberen. Voor een start met Windows: pas dan mag
  // het venster uit de taakbalk (flutter_window.cpp, NaKleinStarten).
  void BijGezet(std::function<void()> bij_gezet) { bij_gezet_ = std::move(bij_gezet); }

  // Voor de toets.
  HWND venster() const { return venster_; }

 private:
  static LRESULT CALLBACK Proc(HWND venster, UINT bericht, WPARAM wparam, LPARAM lparam) noexcept;
  LRESULT Verwerk(UINT bericht, WPARAM wparam, LPARAM lparam) noexcept;
  void Menu(int x, int y);
  NOTIFYICONDATAW Gegevens() const;

  std::function<void()> bij_openen_;
  std::function<void()> bij_mini_;
  std::function<void()> bij_afsluiten_;
  std::function<void()> bij_gezet_;
  HWND venster_ = nullptr;
  HICON beeld_ = nullptr;
  UINT taakbalk_nieuw_ = 0;
  bool gewild_ = false;
  bool staat_ = false;
  bool menu_open_ = false;
  int pogingen_ = 0;
};

#endif  // RUNNER_ICOON_H_
