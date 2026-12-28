#ifndef RUNNER_MINI_H_
#define RUNNER_MINI_H_

// De mini-speler: een klein los venster met een draaiende cd (Saber, 28-12-2026). Zie
// docs/superpowers/specs/2026-12-28-mini-speler-pc-design.md.
//
// **Windows draait de cd, niet de app.** Dart tekent lagen (achtergrond, cd, knoppen, tijd) en geeft ze
// een keer door; draaien, omdraaien en inschuiven zijn animaties die de samensteller van Windows (DWM) zelf
// uitvoert. De app maakt er geen enkel beeld voor, ook niet als het venster uren open staat.
//
// **Maar draaien kost toch stroom**, en dat is gemeten (28-12-2026, RTX 4070, scherm van 143 Hz): 11 W met een
// stil scherm, 25 W met een draaiende cd. Minder beelden per tel helpt niet: zelfs een keer per tel iets
// verzetten houdt de videokaart op 22 W. Alleen stilstaan helpt. Is er vijf minuten niemand aan de pc, of staat
// de batterijbesparing aan, dan loopt de cd uit ("rust"), en hij draait verder zodra je de muis beweegt.
//
// **Het weet niets van muziek.** Muis en wiel gaan met hun plek naar Dart; wat daar zit, weet Dart.
//
// Alleen Windows zelf, geen Flutter: zo is dit los te bouwen en te toetsen. Het kanaal: mini_kanaal.h.

#include <windows.h>

#include <d3d11.h>
#include <dcomp.h>
#include <wrl/client.h>

#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <vector>

class Mini {
 public:
  // [wat]: "binnen" en "buiten" (de muis), "op" ([getal] = de knop onder de muis, of -1), "druk", "sleep" (met
  // een knop ingedrukt), "tik", "los" (niet op een gewone manier losgelaten), "wiel" ([getal] = de draai),
  // "menu" (rechtsklik), "keuze" ([getal] = de id), "plek" (het venster staat ergens anders, of op een andere
  // schaal), "rust" ([getal] = 1: er kijkt niemand), "opnieuw" (de videokaart begon opnieuw: elke laag moet nog
  // eens) en "dicht". [x] en [y] in beeldpunten van het venster; bij "plek" die van het scherm.
  struct Gebeurtenis {
    const char* wat;
    int x = 0;
    int y = 0;
    int getal = 0;
  };
  struct Keuze {
    int id = 0;  // 0 = een streepje.
    std::wstring tekst;
    bool aan = false;
    std::vector<Keuze> onder;
  };
  struct Vlak {
    int x = 0, y = 0, b = 0, h = 0, straal = 0;
  };

  // [hoofdvenster]: de eigenaar. Flutter telt losse vensters bij het afsluiten, zie icoon.h.
  Mini(HWND hoofdvenster, std::function<void(const Gebeurtenis&)> meld);
  ~Mini();

  Mini(const Mini&) = delete;
  Mini& operator=(const Mini&) = delete;

  // Nog niet te zien: dat komt bij de eerste [Toon]. [b] en [h] op schaal 1. Zonder [plek] rechtsonder. Nee:
  // DirectComposition lukt hier niet.
  bool Open(std::optional<POINT> plek, int b, int h, bool boven);
  void Sluit();
  bool open() const { return venster_ != nullptr; }
  double schaal() const;

  // Een andere maat, op schaal 1. Blijft op het scherm.
  void Maat(int b, int h);
  void Boven(bool aan);
  // Alleen deze vlakken bestaan: ernaast klik je op wat eronder ligt. Leeg = het hele venster.
  void Vorm(const std::vector<Vlak>& vlakken);
  // Waar je drukt zonder dat het venster meesleept, en waar de muis een hand wordt.
  void Knoppen(std::vector<Vlak> knoppen);

  // Een laag: [rgba] is voorvermenigvuldigd, [b] x [h]. Een hogere [z] ligt erboven. Zonder [rgba]: alleen
  // verplaatsen.
  bool Laag(int z, int x, int y, int b, int h, const uint8_t* rgba, size_t bytes);
  void LaagWeg(int z);
  void Zicht(int z, bool aan);
  // De lagen [weg] klappen dicht, en daarna klappen [komt] open: de cd draait zich om, met zijn glans en schaduw.
  void Wissel(const std::vector<int>& weg, const std::vector<int>& komt, double tellen);
  // Buiten dit vlak (van het venster) is laag [z] niet te zien.
  void Klem(int z, const std::optional<Vlak>& vak);
  // Laag [z] komt van [dx], [dy] naar zijn plek geschoven.
  void Schuif(int z, int dx, int dy, double tellen);
  void Draaier(int z);
  // Nee, of er kijkt niemand: de cd loopt uit.
  void Draai(bool aan);
  // Alles van hierboven in een keer tonen. Nee: de videokaart is opnieuw begonnen, en elke laag moet nog eens.
  bool Toon();

  // De keuze komt als "keuze".
  void Menu(int x, int y, std::vector<Keuze> keuzes);

  // Het hoofdvenster hoorde dat de schermen anders zijn.
  void SchermAnders();

  HWND venster() const { return venster_; }

  // Zo lang niemand aan de pc: rust. Los te zetten voor de toets.
  void RustNa(DWORD ms) { rust_na_ = ms; }

 private:
  struct Laagje {
    Microsoft::WRL::ComPtr<IDCompositionVisual2> buiten;  // Bijsnijden, op zijn plaats in het venster.
    Microsoft::WRL::ComPtr<IDCompositionVisual2> plek;  // Schuiven en omklappen.
    Microsoft::WRL::ComPtr<IDCompositionVisual2> beeld;  // Draaien.
    Microsoft::WRL::ComPtr<IDCompositionSurface> vlak;
    int x = 0, y = 0, b = 0, h = 0;
    bool zicht = true;
  };

  static LRESULT CALLBACK Proc(HWND venster, UINT bericht, WPARAM wparam, LPARAM lparam) noexcept;
  LRESULT Verwerk(UINT bericht, WPARAM wparam, LPARAM lparam) noexcept;
  bool MaakToestel();
  void LaatLos();
  void Volgorde();
  void Beweeg(bool aan);
  void KijkRust();
  void KijkToestel();
  void ZetDraai();
  void ZetBreedte(Laagje& laag, IDCompositionAnimation* loop);
  double Hoek() const;
  int KnopOp(int x, int y) const;
  void Meld(const char* wat, LPARAM plek = 0, int getal = 0);
  void ToonMenu();

  HWND hoofdvenster_ = nullptr;
  HWND venster_ = nullptr;
  std::function<void(const Gebeurtenis&)> meld_;

  Microsoft::WRL::ComPtr<ID3D11Device> d3d_;
  Microsoft::WRL::ComPtr<ID3D11DeviceContext> d3d_werk_;
  Microsoft::WRL::ComPtr<IDCompositionDesktopDevice> toestel_;
  Microsoft::WRL::ComPtr<IDCompositionTarget> doel_;
  Microsoft::WRL::ComPtr<IDCompositionVisual2> stam_;
  std::map<int, Laagje> lagen_;
  std::vector<Vlak> knoppen_;
  std::vector<Keuze> keuzes_;
  POINT menu_plek_{};

  int breed_ = 0, hoog_ = 0;  // Op schaal 1.
  int draaier_ = -1;
  bool wil_draaien_ = false;
  bool rust_ = false;
  DWORD rust_na_ = 5 * 60 * 1000;
  bool draait_ = false;
  bool loopt_uit_ = false;
  double hoek_ = 0;               // Bij het begin van deze beweging.
  unsigned long long sinds_ = 0;  // Wanneer die begon.
  unsigned long long volgende_poging_ = 0;

  bool muis_binnen_ = false;
  bool gedrukt_ = false;
  int knop_ = -1;       // Onder de muis.
  int druk_knop_ = -1;  // Waar de druk begon.
  POINT druk_plek_{};
};

#endif  // RUNNER_MINI_H_
