# Mini-speler op de pc: plan

**Doel:** het venstertje uit [het ontwerp](../specs/2026-12-28-mini-speler-pc-design.md), na de widgets op de gsm.

**Grenzen:** enkel Windows. De uitgave van de gsm-widgets (3.9.851) wacht hier niet op. Geen nieuwe pakketten. De app maakt voor het
draaien geen beelden.

1. **Proef in C++**: venster met lagen, draaien, omklappen, inschuiven, slepen, menu, rust; stroom gemeten. ✓
2. **De vormen** (`mini_teken.dart`, toets `mini_teken_test.dart`): elke knop binnen de vorm, geen twee over elkaar, tien vormen als
   plaatje nagekeken. ✓
3. **De brug krijgt een andere kant** (`WidgetKant`; toets `widget_brug_test.dart`): `volume{op}`, `spoel{ms}`. ✓
4. **Het venster in Dart** (`mini_venster.dart`, toets `mini_venster_test.dart`): alleen wat veranderde, klikken, schuiven, wiel, menu,
   onthouden, videokaart die opnieuw begint. ✓
5. **Aansluiten** (`main.dart`, `settings.dart`, `icoon_bij_de_klok.dart`, `mini_speler_knop.dart`, runner; toets
   `mini_aansluiting_test.dart`). ✓
6. **Proef met een nepspeler** in een los Flutter-project met dezelfde runner: hoofdvenster klein, verborgen en nooit geopend. ✓
7. **Mutatieproef, hele reeks, codecontrole, bouwstraat.**
8. **Op de echte pc**, als er niets speelt en Saber thuis is: openen via beide wegen, tweede scherm, herstart, stroom.

## Waar het mis kan gaan

- Een groep speakers als gekozen zone: volume en vorige/volgende gaan naar de leider.
- Een radio die stopt terwijl het venstertje openstaat: na 30 minuten de laatste platen.
- Een album zonder cd-scan of zonder hoes: getekende cd, en geen kleuren van het vorige nummer.
- Het scherm waar hij stond is weg: hij komt terug op een scherm dat er wel is.
- Heel lange titels, en Japanse of Arabische letters in het lcd-schermpje: wat dat niet kent, komt er in gewone
  letters.
