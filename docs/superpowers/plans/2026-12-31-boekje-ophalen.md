# Boekje, fase 2: ophalen, delen en tonen

**Doel:** elk album met een boekje opent meteen, op elk toestel, met het bladeren uit fase 1.
**Aanpak:** de pc zoekt de scans, maakt er losse bladzijden van en bewaart die. Toestellen vragen ze aan de pc. Is de pc weg, dan
maakt het toestel het boekje zelf met dezelfde code. **Ontwerp:** `docs/superpowers/specs/2026-12-31-boekje-design.md`.

## Vaste regels
- Zes scans tegelijk, elke scan één keer. MusicBrainz en Discogs via hun bestaande rijen.
- Een storing is geen "geen boekje": alleen een echt antwoord wordt een maand onthouden.
- Bladzijde hoogstens 1400 px hoog; op mobiele data 900 px. Losse pagina's komen uit de kopie van 1200, dubbele uit het origineel.
- Geen ui-decodering op de achtergrond van de pc (crash in het stuurprogramma): ffmpeg, of package:image in een isolate.
- Alleen cd-uitgaven. Minstens vier echte bladzijden, anders geen boekje en geen knop.

## Waar het mis kan gaan (elk een toets)
1. Archief antwoordt niet, of halverwege niet meer: niets onthouden als "geen", later verder waar het bleef.
2. Een scan die geen beeld is (pdf, kapot): die bladzijde blijft leeg, de rest werkt.
3. Twee schermen vragen hetzelfde boekje tegelijk: één keer ophalen.
4. Album krijgt een andere vaste persing: ander boekje.
5. Toestel op mobiele data: alleen de open bladzijden en die ernaast.

## Taken
1. `lib/boekje/paren.dart`: `stelSamen(List<Scan>) -> Samenstelling`, `lijkt(a, b)`. Toets `test/boekje_paren_test.dart` met de vier persingen.
2. `lib/boekje/knippen.dart`: `randen(grijs, w, h) -> Randen`, `knipMetFfmpeg`, `knipHier`. Toets `test/boekje_knippen_test.dart`.
3. `lib/boekje/maker.dart`: `BoekjeMaker.maak(BoekjeVraag, map, opBlad)` met een `BoekjeBron` ernaast (MusicBrainz, archief, Discogs).
   Toets `test/boekje_maker_test.dart` met een nagebootste bron.
4. `lib/boekje/dienst.dart`: `BoekjeDienst` (schijf, geheugen, één keer tegelijk, voorrang), `veeg()` voor de achtergrond.
   Toets `test/boekje_dienst_test.dart`.
5. Server `/api/boekje` en `/api/boekje/blad`, client `boekje()` en `boekjeBlad()`, ook van buiten. Toets `test/boekje_lan_test.dart`.
6. `lib/boekje/scherm.dart` + `knop.dart`: laden, zoomen, kleur uit de hoes, geluid, trilling, kantelen, afstandsbediening.
   Toets `test/boekje_scherm_test.dart` op gsm rechtop en liggend, iPad, pc en tv.
7. Knop op de albumpagina en op Nu speelt, schakelaar in Instellingen, oude `booklet_view.dart` weg.
8. Volle toetsreeks, proef, uitleveren.
