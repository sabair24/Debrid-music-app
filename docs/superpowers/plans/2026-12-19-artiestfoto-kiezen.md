# Foto kiezen: bouwplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.
> Saber keurde het ontwerp goed op 19-12-2026 en vroeg erbij dat een wijziging "direct overal goed" staat. Uitvoering: native.

**Goal:** Een scherpe artiestfoto kiezen, zoeken op Google en verwijderen zonder de app te verlaten, en direct goed op elk toestel.

**Architecture:** Alle keuzes van een artiest blijven één `vak` (soort → waarde) in `artist_art_choice.json` op de pc. Zuivere regels
in `artiestfoto.dart` maken uit een oud vak een nieuw; één bewerking brengt het hele vak naar de pc; de pc bewaart het origineel
in `artiestfotos/` en stuurt het vak meteen over de open zonelijn naar elk toestel. Een los fotodeel in het merkteken van de
catalogus voorkomt dat elk toestel daarna 3,6 MB ophaalt.

**Tech Stack:** Flutter 3.50.1, flutter_inappwebview 6.1.5 (er al), image_picker + desktop_drop (nieuw).

**Spec:** docs/superpowers/specs/2026-12-19-artiestfoto-kiezen-design.md

## Global Constraints
- Elke zin in de app in het Nederlands; elk scherm: gsm (ook liggend), pc, Mac, iPad staand en liggend, Shield.
- Shield: toont mee, niets te kiezen, te bewerken of te verwijderen.
- Een niet-bijgewerkt toestel toont de keuze nog: `backdrop` blijft een webadres.
- Van buiten alleen adressen die door `adresVanBuitenMag` komen, of een eigen foto (`https://pc.invalid/artiestfoto/<hash>.jpg`).
- Nieuwe toetsbestanden ook in de lijst van `.github/workflows/build-release.yml`. Geen `dart format`.

## Review Focus
1. Een toestel dat de melding mist (app in de achtergrond, mobiele data): krijgt de foto bij de eerstvolgende catalogus.
2. Twee toestellen kiezen kort na elkaar: de laatste wint overal, geen half vak.
3. Een site geeft een pagina of een kapot bestand in plaats van een foto: niets bewaren, zeggen waarom.
4. Een heel groot beeld (meer dan 24 MB, of 12.000 pixels): weigeren of verkleinen, de pc loopt niet vol.
5. Alle foto's van een artiest verwijderd: naam op een effen achtergrond, geen lus en geen lege tegel.

---

### Task 1: De regels (`lib/artiestfoto.dart`)
**Files:** Create `lib/artiestfoto.dart`, `test/artiestfoto_test.dart`; Modify `lib/beeldvorm.dart` (`kArtSoorten`).
**Produces:** `enum Fotoplek { alle, breed, staand, rond }`; `kSoortGeenFoto='geen_foto'`, `kSoortNooitMeer='nooit_meer'`,
`kSoortEerder='eerder'`, `kSoortKopRond='kop_rond'`; `String fotoHash(String adres)` (sha1-hex);
`String eigenFotoAdres(String hash)`; `bool isEigenFoto(String adres)`;
`Map<String,String> metFoto(Map<String,String> vak, String adres, {Fotoplek plek, Map<String,String> koppen})`;
`Map<String,String> zonderFoto(Map<String,String> vak, {required Set<String> weg, String? volgende})`;
`Map<String,String> appKiest(Map<String,String> vak)`; `List<String> eerdereFotos(vak)`; `Set<String> nooitMeer(vak)`;
`String? rondAdres(vak)`; `Map<String,String> schoonVak(Map ruw, {required bool vanBuiten, required bool Function(String) mag})`.
- [ ] Toetsen: nieuwe foto voor alles wist `backdrop_staand`, `portrait` en elke oude uitsnede, houdt `logo`, zet de vorige
  vooraan in `eerder` (hoogstens vijf, geen dubbele, nooit de huidige); per plek raakt alleen die plek; verwijderen met `volgende`
  zet die en schrijft `weg` in `nooit_meer`; zonder `volgende` komt `geen_foto=1` en geen adres; opnieuw kiezen haalt een adres uit
  `nooit_meer` en wist `geen_foto`; `schoonVak` gooit onbekende soorten, verboden adressen en kapotte uitsneden weg.
- [ ] Rood, bouwen, groen, commit.

### Task 2: De kast op de pc en de route
**Files:** Create `lib/artiestfoto_kast.dart`, `test/artiestfoto_kast_test.dart`; Modify `lib/lan/server.dart`, `lib/lan/client.dart`.
**Produces:** `class FotoKast { FotoKast(String Function() map, {Future<Uint8List?> Function(String) haalWeb});
Future<Uint8List?> lees(String hash); Future<bool> bewaar(String hash, Uint8List b); Future<Uint8List?> haal(String adres); }`;
`GET/POST /api/artiestfoto/<hash>` (GET met `?w=`); `RemoteClient.artiestFoto(hash, {w})`, `RemoteClient.stuurArtiestFoto(hash, bytes)`.
- [ ] Toetsen over een echte server: bytes heen en terug gelijk; `w` geeft een kleiner beeld; een hash die bij geen keuze hoort
  geeft 404 (geen open doorgeefluik); een pagina of meer dan 24 MB geeft een weigering en geen bestand; van buiten mag de route.

### Task 3: Eén bewerking, direct overal
**Files:** Modify `lib/library.dart`, `lib/lan/server.dart`, `lib/lan/catalog.dart`, `lib/zone_lijst.dart`, `lib/main.dart`; Create `test/artiestfoto_direct_test.dart`.
**Produces:** `LibraryStore.artiestVak(artist)`, `Future<void> zetArtiestVak(String artist, Map<String,String> vak)`,
`Stream<ArtiestFotoWissel> artiestFotoWissels`, `void neemArtiestVakOver(String sleutel, Map<String,String> vak, {String? van, String? naar})`;
op `artiestVak`; lijnbericht `artiestfoto`; merkteken `"<aantal>-<rest>-<foto>"`.
- [ ] Toetsen: keuze op toestel A staat binnen 2 s op toestel B zonder nieuwe catalogus (tel de verzoeken); gemiste melding → de
  volgende catalogus brengt hem; een andere wijziging ertussen → wel een nieuwe catalogus; ook `setKop` en keuzes op de pc zelf.

### Task 4: Ophalen en tekenen
**Files:** Create `lib/artiestfoto_haler.dart`, `test/artiestfoto_haler_test.dart`; Modify `lib/main.dart` (ArtistBackdrop, ArtistHero, artiestpagina, ArtiestPortret).
**Produces:** `class ArtiestFotoHaler { Future<Uint8List?> haal(String adres, {int? lang}); Uint8List? inGeheugen(String adres, {int? lang}); }`, globaal `artiestFotoHaler`.
- [ ] Volgorde geheugen → schijf → pc → web; rondjes en kaarten volgen de gekozen foto; `geen_foto` toont nergens een foto.

### Task 5: Voorvertoning voor elk scherm en het rondje
**Files:** Modify `lib/ui/kopbewerker.dart`, `lib/ui/kopfoto.dart`; Test `test/kopbewerker_test.dart`.
- [ ] De bewerker kan een nieuwe foto tonen voor hij bewaard is, met een strook van alle schermen en het rondje; Bewaar geeft alle uitsneden in één keer.

### Task 6: Het venster Foto kiezen
**Files:** Create `lib/ui/foto_kiezen.dart`, `lib/artiestfoto_bronnen.dart`, `test/foto_kiezen_test.dart`; Modify `lib/main.dart` (ArtistArtGallery weg), `lib/fotomaat.dart` (`FotoOordeel`).
- [ ] Huidige foto met maat en oordeel; scherpste eerst; te klein achter "Alles tonen (n)"; onbekende maat gemeten; verwijderen met de twee keuzes; eerder gekozen; laat de app kiezen; link plakken.

### Task 7: Google in de app
**Files:** Create `lib/foto_op_pagina.dart`, `lib/ui/foto_zoeken.dart`, `test/foto_op_pagina_test.dart`.
- [ ] De balk leest het grootste zichtbare beeld, nooit een miniatuur; ophalen met de pagina als verwijzer, en anders uit de pagina zelf.

### Task 8: Eigen foto's
**Files:** Modify `pubspec.yaml`, `ios/Runner/Info.plist`, `lib/ui/foto_kiezen.dart`.
- [ ] Fotogalerij op gsm en iPad, bestand of slepen op pc en Mac; verkleind tot 3840 lang.

### Task 9: De plekken en "Wazige foto's"
**Files:** Modify `lib/main.dart`, instellingen; Create `lib/ui/wazige_fotos.dart`, test.
- [ ] Artiestenlijst (rechtsklik, lang drukken), Nu speelt, de foto zelf; lijst kleinste eerst, na Bewaar de volgende; niets daarvan op de Shield.

### Task 10: Alles samen
- [ ] Elk scherm nagetekend, mutaties, hele reeks, proefbouw (ook Apple, er zijn nieuwe pakketten), uitgeven als 3.9.827.
