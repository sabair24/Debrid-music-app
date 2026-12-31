# Boekje, fase 1: het bladeren

**Doel:** een los onderdeel dat een boekje laat bladeren met buigend papier, licht en schaduw, gemeten op pc en Android-simulator.
**Aanpak:** elk blad is een net van punten dat per beeld berekend en met `Canvas.drawVertices` getekend wordt. De rekenkant is los van
Flutter-schermen, zodat hij te toetsen is. **Ontwerp:** `docs/superpowers/specs/2026-12-31-boekje-design.md`.

## Vaste regels
- Geen extra pakket. Werkt met Impeller (Android, iOS, Mac) en Skia (Windows).
- Vlot tempo: veer 9 los, 26 onder de vinger. Zijdeglans. Recht voor je.
- Niets op de echte gsm of Shield zonder ja van Saber.

## Waar het mis kan gaan (elk een toets)
1. Boekje met 2 bladzijden (1 blad), of nog geen enkel beeld geladen: tekent papier, geen fout.
2. Snel achter elkaar tikken of van voor naar achter springen: alle bladen eindigen goed.
3. Vinger loslaten buiten het scherm of een tweede vinger: het blad valt terug of om, blijft nooit hangen.
4. Scherm draaien of venster verkleinen tijdens het omslaan: past weer in beeld.
5. Animaties uit in het toestel: meteen de volgende bladzijde.

## Taken
1. `lib/boekje/vorm.dart`: `BladVorm.bereken(t, dR, dL, open, wring)` (papier rekt niet, geen sprongen), `Camera.voor(...)`
   (heel boekje of één bladzijde in beeld), `BoekStand` (t per blad, open, verschuiving). Toets `test/boekje_vorm_test.dart`.
2. `lib/boekje/licht.dart`: helderheid, glans, vouw en zachte schaduw per punt. Toets `test/boekje_licht_test.dart`.
3. `lib/boekje/schilder.dart`: `BoekSchilder` (volgorde van de bladen, voor- en achterkant, papierrand). Toets
   `test/boekje_schilder_test.dart` leest echte beeldpunten.
4. `lib/boekje/bladerboek.dart`: `Bladerboek` + `BladerRegelaar` (slepen, tikken, toetsen, één bladzijde). Toets
   `test/bladerboek_test.dart`.
5. Proefapp in de scratchpad met Thriller: Windows (release) en simulator, met tijd per beeld. Pas daarna fase 2 (ophalen en delen).
