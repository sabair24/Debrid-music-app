# Smaakprofiel: plan

**Doel:** één smaakprofiel dat Ontdek, Aanbevolen, Nieuwe releases en "Zeg wat je wil horen" stuurt, met een scherm.
**Spec:** `docs/superpowers/specs/2026-12-23-smaakprofiel-design.md` · **Uitvoering:** in deze sessie, toets eerst.

## Vast voor elke taak

Nederlands, regels ≤ 120 tekens, geen `dart format`. Nieuwe toetsen in de lijsten van `build-release.yml`. Nieuwe paden op de witte
lijst van `weigerVanBuiten`. Shuffle, zoeken en radiokeuze blijven gelijk. Elk scherm: gsm (ook liggend), iPad, pc 2560×1440, Mac, tv.

## Waar het mis kan gaan (elk met een toets)

1. Overslaan telt ergens toch als minpunt → gewicht gelijk met en zonder `overgeslagen`.
2. Een speaker telt een nummer twee keer, of telt spoelen als luisteren.
3. Een lege of kapotte geschiedenis wist het bewaarde bestand.
4. Een late op van een toestel dat offline was, zet een nieuwere bijsturing terug.
5. ⊘ op een artiest: hij blijft weg uit Ontdek en Aanbevolen, ook als hij al in de voorraad zat.

## Taken

- [x] **1. Last.fm weigert netjes** — `lastfm.dart`: `LastfmWeigering? weigering`, `bijWeigering`; na 403 of fout 10/26/33 een dag niet
  vragen en het bewaarde antwoord geven, hoe oud ook. Toets: `lastfm_weigering_test.dart`.
- [x] **2. Geschiedenis blijvend** — `luistergeschiedenis.dart`: `Luistergeschiedenis.laad/bewaar/vanBuffer`, route
  `/api/luistergeschiedenis`. `haalGeschiedenis` wordt hierdoor vervangen. Toets: `luistergeschiedenis_test.dart`.
- [x] **3. Speakers tellen mee** — `cast_manager.dart`: `bijGehoord(id, speaker)`, één keer per beurt, `telMeeAlsGespeeld` op
  opgetelde luistertijd. Toets: `speaker_telt_mee_test.dart`.
- [x] **4. Deezer neemt over** — nieuwe artiesten, "Past", bekende nummers.
- [x] **5. Gedeelde staat** — ops `zelf` {trackId | artiest} en `smaak` {soort, naam, v}; `zelfGekozen`, `smaakSturing` in
  `state_store.dart`; de laatste op `at` wint. Speler: `bijZelfGekozen`. Toets: `smaak_staat_test.dart`.
- [x] **6. Het gewicht** — `smaak.dart` + `relevantie`; `kiesZaden`, `ontdekGewicht` zonder eigen bonussen; vroeger-factor;
  ⊘ in `zichtbaar`. Toets: `smaak_test.dart`.
- [x] **7. De AI krijgt het profiel** — `smaakZin()` in `maakRadioplan`, `maakAiLijst`, `ontdekPrompt`.
- [x] **8. Het scherm** — `/api/smaak`, `smaak_scherm.dart`, ingang in Ontdek en Instellingen. Toets: `smaak_scherm_test.dart`.
- [ ] **9. Alles** — analyze (151), volledige reeks, mutaties, schermen natekenen, proef, uitgeven, pc bijwerken.
