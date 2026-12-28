# Muziekwidgets op de gsm: bouwplan

**Goal:** Vijf muziekwidgets met een draaiende cd op het startscherm van de gsm, bedienbaar met de app open en dicht.

**Architecture:** Dart maakt één stand en stuurt wijzigingen over een MethodChannel. Kotlin bewaart die op schijf en tekent RemoteViews;
de launcher draait de cd zelf. Knoppen gaan terug over hetzelfde kanaal, of starten de speler zonder scherm.

**Tech Stack:** Flutter 3.50, Kotlin, AppWidgetProvider/RemoteViews. Geen nieuwe pakketten.

**Spec:** `docs/superpowers/specs/2026-12-28-widget-gsm-design.md`

## Global Constraints

- minSdk 24; schalen, ronde hoeken en previews vanaf API 31, daaronder de vaste maten van de layout.
- Ontvangers alleen in `src/telefoon/AndroidManifest.xml`.
- Kanaal `debridmusic/widget`. Dart→Kotlin: `klaar`, `stand`. Kotlin→Dart: `knop`, `aantal`.
- Nooit `setRequestedFrameRate` via RemoteViews (breekt de widget).
- Teksten Nederlands, regels ≤ 120 tekens, geen `dart format`. Nieuwe toetsen in `build-release.yml`.

## Review Focus

- App dicht en op ▶ getikt: de muziek begint, en niet pas na een tweede tik.
- Proces weg terwijl de widget "speelt" toont: hij staat stil na het einde van het nummer.
- Zone op afstand speelt: volume en knoppen gaan naar de zone, niet naar de gsm.
- Titel van 80 tekens, geen artiest, geen hoes: geen lege of overlopende vakken.
- Snel vijf keer op volgende: de laatste stand wint, geen oude hoes bij een nieuw nummer.

## Taken

### 1. De stand (`lib/widget_stand.dart`, `test/widget_stand_test.dart`)
- [ ] `WidgetStand` met `titel, artiest, album, sleutel, speelt, positieMs, duurMs, op, shuffle, herhaal, volume?, hart?, waar?, radio,`
      `vinyl, vlekken, straks, platen, hoes, schijf, achter`; `Map<String, Object?> toMap()`.
- [ ] `bool standVeranderd(WidgetStand? oud, WidgetStand nieuw)`: positie telt alleen bij een sprong van meer dan 1500 ms tegen
      de verwachte plek.
- [ ] `List<StraksRegel> straksUit(List<Track> rij, int nu, {int hoeveel = 3})`.
- [ ] `List<Album> laatstePlaten(...)`: vier, ontdubbeld, laatst gehoord eerst, aangevuld met laatst toegevoegd.
- [ ] `int volumeNaTik(int nu, int vakje)`: `vakje*10`, hoogstens `nu+20`.

### 2. De brug (`lib/widget_brug.dart`, `test/widget_brug_test.dart`)
- [ ] `WidgetBrug` met een nep-kanaal te toetsen: niets sturen zonder widgets; één bericht voor drie meldingen in dezelfde ronde;
      beelden naar `<map>/<sleutel>_hoes|_schijf|_achter`, nagekomen beeld van een vorig nummer weg; oude bestanden opgeruimd.
- [ ] Knoppen: `speel, pauze, volgende, vorige, shuffle, herhaal, hart, volume, zachter, harder, straks, plaat, schud, radio, verder`.
      `speel` en `verder` wachten hoogstens 8 s op de herstelde wachtrij. Antwoord: `null` of een reden.
- [ ] Aansluiten in `main.dart` naast `initNowPlaying`.

### 3. Kotlin: opslag, beelden, tekenen (`widget/`)
- [ ] `WidgetOpslag.kt` (stand.json, omgedraaid, hoek), `WidgetBeelden.kt` (achtergrond, cd met etiket, achterkant, kleine hoezen),
      `WidgetTekenaar.kt` (stand + maat → RemoteViews), `Widgets.kt` (vijf providers), `WidgetKnop.kt`, `WidgetBrug.kt`,
      `MuziekOnderdelen.kt` (AppComponentFactory: kanaal klaar als de speler zonder scherm start).
- [ ] Layouts `w_a_22 … w_e_44`, `w_leeg_*`, vectoren, `anim/`, `xml/widget_*.xml` met `previewImage`.
- [ ] Glans, zilveren cd en plaat uit de app zelf getekend (toets die ze wegschrijft).

### 4. Bewijzen
- [ ] Emulator: 14 vormen naast de voorbeelden; knoppen met app open, achtergrond, dicht; zone via een nep-pc; lange titel.
- [ ] Mutaties op de nieuwe regels, hele toetsreeks, analyze ≤ 151.
- [ ] S26 (draadloos, adres vragen): opnieuw meten met de echte widget.
- [ ] Proef op GitHub en uitgeven als 3.9.851.
