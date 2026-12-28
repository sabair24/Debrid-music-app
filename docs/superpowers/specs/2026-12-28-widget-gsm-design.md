# Muziekwidgets op het startscherm van de gsm

Goedgekeurd door Saber op 28-12-2026 ("ja" op "Mag ik dit zo bouwen?"), na vijf voorbeelden en zestien keuzes.
Voorbeeld en maatstaf voor de vormen: https://claude.ai/artifact/PFAmvuMGwqvFraSg4szBJM. Daarna volgt het pc-venster, apart.

## Waarom

Bedienen zonder de app te openen, met een draaiende cd die er mooi uitziet. "Wow effect, mooi en vlot", en kritisch op
batterij en prestaties.

## Wat er komt

| Widget | Formaten |
|---|---|
| A. Uit de hoes | 2×2, 4×2, 4×4 |
| B. Zwevende cd | 2×2, 4×2, 4×4 |
| C. Opkomst | 2×2, 4×2, 4×4 |
| D. Balk | 4×1, 4×2, 4×4 |
| E. Discman | 4×2, 4×4 |

- **Bediening:** afspelen/pauze, vorige, volgende, shuffle, herhalen, volume. Volume gaat over wat je hoort: de zone die speelt,
  anders de gsm. Slepen kan niet in een Android-widget: − en +, en tien vakjes om op te tikken.
- **De cd** draait zolang er muziek speelt en loopt uit bij pauze. In batterijbesparing of onder 20 % staat hij stil.
  Een tik op de cd draait hem om naar de achterkant van de hoes. Geen scan: de getekende cd van de app, een plaat bij vinyl.
- **Groot (4×4):** hartje, speaker kiezen, radio van dit nummer (A, C, D; B hartje, E hartje en speaker), en de drie volgende
  nummers (D).
- **Verder:** de tijd loopt vanzelf, de balk springt af en toe; op welke speaker het speelt; een klein knopje opent de app.
- **Speelt er niets** (geen nummer, of een half uur pauze): de vier laatste platen, "Shuffle alles" en verder waar je was. Ook als
  de app dicht is.
- **Niet:** kwaliteitslabel, slaaptimer, trillen, bewegende staafjes, iPad, Mac, Shield.

## Hoe

**Gekozen: een gewone Android-widget (RemoteViews), met de draai als `layoutAnimation` in de launcher.** Bewezen op de emulator en op
de S26: hij blijft draaien zonder dat de app iets doet, en een tekstwijziging stoort hem niet. De app tekent geen beelden.

- *Remote Compose:* meer vrijheid, maar alleen als alpha uit. Afgevallen.
- *Glance:* schrijft uiteindelijk dezelfde RemoteViews, maar laat `layoutAnimation` niet toe zonder eigen layouts. Afgevallen.
- *Zelf beelden sturen:* 60 keer per seconde een bitmap naar de launcher; onbetaalbaar voor de batterij. Afgevallen.

Drie delen:

1. **Dart, `widget_stand.dart`** (zuiver): maakt van speler, zone, hartjes en wachtrij één stand.
   **`widget_brug.dart`**: luistert, stuurt alleen een echte wijziging door, zorgt voor hoes, cd-scan en achterkant, en voert knoppen uit.
   Staat er geen widget, dan doet hij niets.
2. **Kotlin, map `widget/`**: bewaart de stand op schijf (dus ook na een herstart te tekenen), bakt achtergrond en cd één keer per
   nummer, en tekent. De maten staan alleen in de layouts; Kotlin schaalt ze naar de echte maat van de widget.
3. **Knoppen**: draait de app, dan via het kanaal. Anders start de knop de speler zonder scherm, zoals een mediaknop dat al doet,
   en gaat de opdracht erheen zodra de speler klaar is. Slaapt de app op de achtergrond, dan gaat er eerst een korte
   voorgronddienst aan: anders geeft Android haar geen internet.

De ontvangers staan alleen in de gsm-versie (`src/telefoon`), niet in die van de Shield.

## Regels

- Stand onbekend is geen "speelt": is het nummer voorbij en meldde de app zich niet meer, dan staat de cd stil.
- Een wissel of een onderbreking ("bezig") telt als spelen, net als op het vergrendelscherm: anders loopt de cd bij elk nummer uit.
- Eén tik op het volume zet het hoogstens 20 punten harder. Een misser op het tiende vakje mag de speaker niet op 100 zetten.
- De balk springt om de 15 s, en alleen met het scherm aan.
- Radio en speaker kiezen openen de app als die geen scherm klaar heeft.
- Zonder scherm staat de lijn met de zones niet open. Een knop vraagt dan eerst aan de pc welke speaker gekozen was
  (`GekozenZone.wachtOpKeuze`, hoogstens 6 s), en doet dan pas iets.
- Wat een knop net opzette, wint van de oude rij die bij het opstarten nog van de schijf komt (`PlayerStore`, `nogDit`).
- Een fout ("Pc niet bereikbaar", "Nummer opent niet") komt op de plek van de titel, met het nummer eronder. Geeft de gsm geen
  geluid, dan staat de cd stil tot er weer muziek klinkt, ook tussen twee pogingen.
- "Aan" (shuffle, herhalen, hartje) is een kleur én een puntje, dus ook zonder kleur te zien.
- Alleen Android 12 en hoger: ouder kent de bouwstenen niet, en ziet geen widgets.
- Onderweg op mobiele data: de scans in gsm-formaat, zoals Nu speelt dat al doet.

## Klaar als

- Alle 14 vormen kloppen met de voorbeelden, op de emulator en op de S26, met lange titels en zonder scan.
- Knoppen werken met de app open, op de achtergrond en dicht; hier en op een zone.
- Verbruik op de S26 opnieuw gemeten met de echte widget: draaiend, stil, een andere app, scherm uit, een andere startpagina.
  Eerste meting met de proefwidget: ongeveer 110 mA extra zolang je naar het startscherm kijkt, daarbuiten 0 beelden.
