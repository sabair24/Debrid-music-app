# Mini-speler: de widgets als los venstertje op de Windows-pc

Hoort bij [de muziekwidgets op de gsm](2026-12-28-widget-gsm-design.md), met dezelfde goedkeuring van Saber op 28-12-2026.
Zijn keuzes voor de pc: "zelf wisselen" (vorm en grootte), "zelf kiezen" (altijd bovenop), openen via "icoontje bij de klok" en
"knop in de app", en niet vanzelf bij het kruisje. Dezelfde voorbeelden zijn de maatstaf.

## Waarom

De muziek zien en bedienen terwijl de app zelf klein of weg is. Mooi, vlot, en zo licht dat het de hele dag open mag staan.

## Wat er komt

- **Een klein venster zonder rand**, in de vijf vormen (Uit de hoes, Zwevende cd, Opkomst, Balk, Discman), elk klein (4×2, de Balk
  4×1) en groot (4×4). Zwevende cd heeft geen vak: de achtergrond van je bureaublad blijft zichtbaar.
- **Rechtsklik:** vorm, klein of groot, altijd bovenop, cd laten draaien, DebridMusic openen, sluiten.
- **Een speldje** in de hoek zodra de muis erop staat: altijd bovenop aan of uit. Ernaast een kruisje.
- **Slepen** overal waar geen knop zit. Het venster onthoudt plek, vorm, grootte en speldje; stond het open toen de app sloot,
  dan staat het er na een start weer.
- **Bediening** zoals op de gsm. Het volume is hier een echte schuif, en het muiswiel erboven werkt ook. Spoelen kan op de
  tijdbalk.
- **Klein** is 344×176 (de Balk 344×84), **groot** 344×372, in punten.
- **Openen:** "Mini-speler" in het menu van het icoontje bij de klok, en een knop in de spelerbalk en in Nu speelt. Nog eens
  kiezen sluit hem.
- **Tik op de cd** draait hem om; het knopje met de pijl opent de app.
- **Speelt er niets:** de vier laatste platen en "Shuffle alles".

## Hoe

**Gekozen: een eigen Win32-venster dat lagen toont met DirectComposition. Dart tekent de lagen, Windows draait de cd.**

De cd is één laag met een oneindige draaiing die Windows zelf uitvoert: de app maakt daar geen enkel beeld voor, net zoals het
startscherm van de gsm dat doet. Achtergrond en tekst worden alleen opnieuw getekend als er iets verandert.

- *Flutters eigen vensters (`_window.dart`):* alleen op het master-kanaal, en er staat bij dat het niet voor echte apps is.
  Afgevallen.
- *Een tweede Flutter-motor (desktop_multi_window):* ruim 100 MB extra geheugen, een tweede kopie van de stand, en 60 beelden per
  seconde uit de app zelf. Afgevallen.
- *Het hoofdvenster klein maken:* dan kan de app niet open naast de mini-speler, en "los venster" was de keuze. Afgevallen.

Vier delen:

1. **`lib/mini/mini_teken.dart`** (met `mini_iconen.dart` en `mini_kleuren.dart`): de vijf vormen, zuiver op een Canvas getekend en
   verdeeld in lagen, met de plek van elke knop erbij. Geen gewone widgets: een laag moet los te maken zijn terwijl het
   hoofdvenster dicht is, en dan tekent Flutter niet.
2. **`lib/mini/mini_venster.dart`**: wat er te zien is, wat een klik doet, en alleen doorgeven wat veranderde. Het is voor de brug
   van de gsm-widget (`WidgetBrug`) gewoon een ander toestel (`WidgetKant`): wat er speelt, de scans, de laatste platen en elke
   knop zijn dus dezelfde code. Staat het venster dicht, dan telt de brug nul widgets en doet ze niets.
3. **`windows/runner/mini.cpp`**: het venster. Neemt lagen aan, draait de cd, knipt af, meldt muis en wiel, en toont het menu. Weet
   niets van muziek. `mini_kanaal.cpp` is de vertaling van en naar Dart.
4. **`lib/ui/mini_speler_knop.dart`** en de regel "Mini-speler" in `windows/runner/icoon.cpp`: hoe je hem opent.

Wat hij toont, is wat de spelerbalk van de app toont: de gekozen zone, ook als deze pc zelf speelt (`Volgbron`, `lokaalVoor: false`).
Het volume is dat van wat je hoort (`volumeDatJeHoort`); heeft een speaker er geen, dan is er geen schuif.

## Stroom, gemeten

Op de pc van Saber (RTX 4070, 2560×1440 op 143 Hz), 28-12-2026: 11 W in rust, 24 tot 27 W met een draaiende cd. Minder beelden per
seconde helpt niet: ook één keer per tel iets verzetten houdt de kaart op ongeveer 22 W. Alleen stilstaan helpt. Daarom:

- Raakt vijf minuten lang niemand de pc aan, of staat batterijbesparing aan, dan loopt de cd uit en verspringt de tijd nog maar om
  de 20 tellen. Eén beweging van de muis en hij draait weer.
- Met "Cd laten draaien" uit verspringt de tijd om de 5 tellen, en elke tel zolang de muis erop staat.

## Regels

- Het hoofdvenster naar de taakbalk of verborgen bij de klok: de mini-speler blijft staan.
- Hij telt niet als venster van de app: het kruisje van de app blijft verbergen, en "Helemaal afsluiten" sluit ook hem.
- Geen knop in de taakbalk en niet in Alt+Tab.
- De cd draait ook als Windows op "minder beweging" staat: daarvoor open je hem. In het menu kan hij stil. In batterijbesparing
  staat hij vanzelf stil.
- Valt zijn scherm weg, dan komt hij terug op een scherm dat er wel is.
- Elke schaal (100 tot 300 %), en verslepen naar een scherm met een andere schaal tekent opnieuw.
- Lukt DirectComposition niet, dan opent hij niet en zegt de app dat; de rest van de app merkt er niets van.

## Klaar als

- De tien vormen kloppen met de voorbeelden, met lange titels en zonder scan.
- Gemeten op de pc van Saber: processor en videokaart met de mini-speler open en draaiend, tegen dicht. De app zelf maakt voor
  het draaien geen beelden.
- Slepen, menu, schuiven, wiel, speldje, plek onthouden, tweede scherm, app klein, verborgen en helemaal afsluiten nagelopen.
