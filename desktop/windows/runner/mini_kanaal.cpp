#include "mini_kanaal.h"

#include <flutter/standard_method_codec.h>

#include <string>
#include <utility>
#include <vector>

#include "utils.h"

namespace {
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

const EncodableValue* Veld(const EncodableMap& m, const char* naam) {
  const auto plek = m.find(EncodableValue(naam));
  return plek == m.end() || plek->second.IsNull() ? nullptr : &plek->second;
}

template <typename T>
const T* Van(const EncodableMap& m, const char* naam) {
  const EncodableValue* v = Veld(m, naam);
  return v == nullptr ? nullptr : std::get_if<T>(v);
}

// Dart stuurt een klein getal als 32 bits en een groot als 64.
int Getal(const EncodableMap& m, const char* naam, int anders = 0) {
  const EncodableValue* v = Veld(m, naam);
  if (v == nullptr || (!std::holds_alternative<int32_t>(*v) && !std::holds_alternative<int64_t>(*v))) {
    return anders;
  }
  return static_cast<int>(v->LongValue());
}

double Tellen(const EncodableMap& m, const char* naam) { return Getal(m, naam) / 1000.0; }

bool Ja(const EncodableMap& m, const char* naam, bool anders = false) {
  const bool* b = Van<bool>(m, naam);
  return b == nullptr ? anders : *b;
}

// Vijf getallen per vlak: x, y, breed, hoog, straal.
std::vector<Mini::Vlak> Vlakken(const std::vector<int32_t>& g) {
  std::vector<Mini::Vlak> uit;
  for (size_t i = 0; i + 4 < g.size(); i += 5) {
    uit.push_back({g[i], g[i + 1], g[i + 2], g[i + 3], g[i + 4]});
  }
  return uit;
}

std::vector<Mini::Keuze> Keuzes(const EncodableList& lijst) {
  std::vector<Mini::Keuze> uit;
  for (const EncodableValue& v : lijst) {
    const auto* m = std::get_if<EncodableMap>(&v);
    if (m == nullptr) {
      continue;
    }
    Mini::Keuze k;
    k.id = Getal(*m, "id");
    k.aan = Ja(*m, "aan");
    if (const auto* t = Van<std::string>(*m, "tekst")) {
      k.tekst = Breed(*t);
    }
    if (const auto* o = Van<EncodableList>(*m, "onder")) {
      k.onder = Keuzes(*o);
    }
    uit.push_back(std::move(k));
  }
  return uit;
}
}  // namespace

MiniKanaal::MiniKanaal(HWND hoofdvenster, flutter::BinaryMessenger* messenger)
    : kanaal_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "debridmusic/mini", &flutter::StandardMethodCodec::GetInstance())),
      mini_(std::make_unique<Mini>(hoofdvenster, [this](const Mini::Gebeurtenis& g) { Meld(g); })) {
  kanaal_->SetMethodCallHandler([this](const flutter::MethodCall<EncodableValue>& oproep,
                                       std::unique_ptr<flutter::MethodResult<EncodableValue>> antwoord) {
    const std::string& wat = oproep.method_name();
    static const EncodableMap leeg;
    const auto* velden = std::get_if<EncodableMap>(oproep.arguments());
    const EncodableMap& m = velden == nullptr ? leeg : *velden;
    if (wat == "open") {
      std::optional<POINT> plek;
      if (Veld(m, "x") != nullptr && Veld(m, "y") != nullptr) {
        plek = POINT{Getal(m, "x"), Getal(m, "y")};
      }
      breed_ = Getal(m, "b");
      hoog_ = Getal(m, "h");
      const bool open = mini_->Open(plek, breed_, hoog_, Ja(m, "boven"));
      antwoord->Success(open ? EncodableValue(mini_->schaal()) : EncodableValue());
    } else if (wat == "sluit") {
      mini_->Sluit();
      antwoord->Success();
    } else if (wat == "boven") {
      mini_->Boven(Ja(m, "aan"));
      antwoord->Success();
    } else if (wat == "teken") {
      antwoord->Success(EncodableValue(Teken(m)));
    } else if (wat == "menu") {
      if (const auto* lijst = Van<EncodableList>(m, "keuzes")) {
        mini_->Menu(Getal(m, "x"), Getal(m, "y"), Keuzes(*lijst));
      }
      antwoord->Success();
    } else {
      antwoord->NotImplemented();
    }
  });
}

MiniKanaal::~MiniKanaal() {
  mini_ = nullptr;
  kanaal_->SetMethodCallHandler(nullptr);
}

void MiniKanaal::Bericht(UINT bericht) {
  if (bericht == WM_DISPLAYCHANGE) {
    mini_->SchermAnders();
  }
}

void MiniKanaal::Meld(const Mini::Gebeurtenis& g) {
  kanaal_->InvokeMethod(g.wat, std::make_unique<EncodableValue>(EncodableMap{
                                   {EncodableValue("x"), EncodableValue(g.x)},
                                   {EncodableValue("y"), EncodableValue(g.y)},
                                   {EncodableValue("getal"), EncodableValue(g.getal)},
                                   {EncodableValue("schaal"), EncodableValue(mini_ ? mini_->schaal() : 1.0)},
                               }));
}

// Alles van een keer tekenen, in een keer te zien. Nee: stuur elke laag opnieuw.
bool MiniKanaal::Teken(const EncodableMap& m) {
  if (!mini_->open()) {
    return true;
  }
  bool gelukt = true;
  // Een andere vorm: de maat en het nieuwe beeld samen, anders zie je even de oude lagen in een ander venster.
  if (const int b = Getal(m, "b"), h = Getal(m, "h"); b > 0 && h > 0 && (b != breed_ || h != hoog_)) {
    breed_ = b;
    hoog_ = h;
    mini_->Maat(b, h);
  }
  if (const auto* weg = Van<std::vector<int32_t>>(m, "weg")) {
    for (const int32_t z : *weg) {
      mini_->LaagWeg(z);
    }
  }
  if (const auto* lagen = Van<EncodableList>(m, "lagen")) {
    for (const EncodableValue& v : *lagen) {
      const auto* l = std::get_if<EncodableMap>(&v);
      if (l == nullptr) {
        continue;
      }
      const auto* punten = Van<std::vector<uint8_t>>(*l, "punten");
      const int z = Getal(*l, "z");
      gelukt = mini_->Laag(z, Getal(*l, "x"), Getal(*l, "y"), Getal(*l, "b"), Getal(*l, "h"),
                           punten == nullptr ? nullptr : punten->data(), punten == nullptr ? 0 : punten->size()) &&
               gelukt;
      mini_->Zicht(z, Ja(*l, "zicht", true));
      const auto* klem = Van<std::vector<int32_t>>(*l, "klem");
      const std::vector<Mini::Vlak> vak = klem == nullptr ? std::vector<Mini::Vlak>() : Vlakken(*klem);
      mini_->Klem(z, vak.empty() ? std::nullopt : std::optional<Mini::Vlak>(vak.front()));
      if (const int ms = Getal(*l, "schuifMs"); ms > 0) {
        mini_->Schuif(z, Getal(*l, "schuifX"), Getal(*l, "schuifY"), ms / 1000.0);
      }
    }
  }
  const auto* dicht = Van<std::vector<int32_t>>(m, "wisselWeg");
  const auto* open = Van<std::vector<int32_t>>(m, "wisselKomt");
  if (dicht != nullptr && open != nullptr) {
    mini_->Wissel(*dicht, *open, Tellen(m, "wisselMs"));
  }
  if (const auto* vorm = Van<std::vector<int32_t>>(m, "vorm")) {
    mini_->Vorm(Vlakken(*vorm));
  }
  if (const auto* knoppen = Van<std::vector<int32_t>>(m, "knoppen")) {
    mini_->Knoppen(Vlakken(*knoppen));
  }
  if (Veld(m, "draaier") != nullptr) {
    mini_->Draaier(Getal(m, "draaier"));
  }
  if (Veld(m, "draai") != nullptr) {
    mini_->Draai(Ja(m, "draai"));
  }
  return mini_->Toon() && gelukt;
}
