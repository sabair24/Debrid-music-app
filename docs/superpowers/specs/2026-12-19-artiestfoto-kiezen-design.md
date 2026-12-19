# Artiestfoto kiezen, zoeken en verwijderen in de app

Saber, 19-12-2026: *"ik vindt het geen goed systeem om de afbeelding link te kopieren is omslagtig, het zou beter direct
zijn in de app, door een zoek functie in de app en download full resolutie via de app, met altijd de hoge resolutie
indicatie eronder"*, en later: *"maak het ook mogelijk om artiest foto's te verwijderen"*.

## Doel

Van "deze foto is wazig" naar een scherpe foto op al zijn toestellen, zonder de app te verlaten en zonder een link te
kopiëren. Altijd zichtbaar hoe groot de foto is en of dat genoeg is.

Niet in deze ronde: albumhoezen (niet beantwoord), automatisch foto's vervangen zonder dat hij kiest.

## Wat er vandaag is

- `ArtistArtGallery` (main.dart): Discogs, TheAudioDB, Deezer, Wikipedia; "Zoeken op internet" opent de browser; een
  plakveld voor een adres.
- Een keuze is een webadres in `artist_art_choice.json`; elk toestel haalt het zelf op. Verdwijnt de site, dan is de
  foto weg (Fergie, 404 op 19-12-2026).
- Gemeten over zijn 102 keuzes: 50 worden meer dan 2,5 keer opgerekt (46 artiesten), kleinste 283 × 186.

## Aanpak: overwogen

| Weg | Voor | Tegen |
|---|---|---|
| **Google Afbeeldingen in een venster in de app (gekozen)** | gratis, alles wat hij kent, geen sleutel | hangt aan een pagina van een ander; niet met een afstandsbediening |
| Beeldzoek-API (Brave) | eigen raster, maat vooraf | account met bankkaart, 5 dollar per 1000 boven het gratis tegoed |
| Alleen vrije bronnen | geen afhankelijkheid | gemeten: 2 extra foto's voor Pat Krimson, 7 voor 2 Fabiola |

De balk leest **de grootste foto die op het scherm staat**, en kent geen namen van Googles pagina-onderdelen. Zo blijft
hij werken als Google zijn pagina verbouwt, en ook op de website zelf ("Bezoeken"). Gemeten: na één tik staat het
origineel (2357 × 2560) in de pagina; miniaturen komen van `*.gstatic.com` en tellen niet mee. Vraagt Google om een
controle of toestemming, dan doet Saber dat zelf in het venster; de app klikt daar niets weg.

## Ontwerp

### 1. Bewaren op de pc
- De keuze blijft een webadres, zodat een toestel dat nog niet bijgewerkt is hem ook begrijpt.
- De pc haalt het origineel op en bewaart het in `artiestfotos/` op de hash van het adres. Een toestel vraagt het eerst
  aan de pc, in de maat van zijn scherm, en pas daarna aan het web.
- Weigert een site de pc, dan haalt het toestel hem op en stuurt de bytes door. Een foto van een eigen toestel gaat
  altijd zo, en krijgt een adres op de pc.
- Adressen van buiten blijven door `adresVanBuitenMag` gaan. Alleen beelden, met een grens op de grootte.
- Eenmalig: de 102 bestaande keuzes ook ophalen en bewaren.
- De laatste vijf keuzes per artiest blijven staan ("Eerder gekozen").

### 2. Het venster "Foto kiezen"
- Bovenaan de foto die er nu staat, met maat en oordeel, en "Verwijder".
- "Zoek op Google", dan de app-foto's, scherpste eerst. Te kleine verborgen met "Alles tonen (n)".
- Onder elke foto: maat, bron, oordeel in kleur én woord (Haarscherp, Scherp genoeg, Wordt wat zacht, Te klein).
  Een onbekende maat wordt gemeten in plaats van "maat onbekend".
- Onderaan klein: fotogalerij (gsm, iPad), bestand of slepen (pc, Mac), link plakken, eerder gekozen, laat de app kiezen.

### 3. Google in de app
- Opent met de naam; bij een dubbelzinnige naam (Wes, Gala, Sade) met een soortwoord erbij. Filter op grote foto's aan.
- Balk onderaan: "2357 × 2560 · Scherp op al je schermen · Gebruik deze". Rood bij te klein, maar het mag.

### 4. Voorvertoning
- Dezelfde foto in de echte kop voor pc/tv, gsm/iPad rechtop, en het rondje, gesneden op het gezicht (`kopfoto.dart`).
  Schuiven en zoomen (`kopbewerker.dart`), dan Bewaar. Per plek een andere foto kan.

### 5. Verwijderen
- Vraagt elke keer: "Andere foto" (de app neemt de volgende en toont deze nooit meer) of "Geen foto" (naam op een effen
  achtergrond). Geldt ook voor een foto die de app zelf vond. Terugdraaien kan via "Eerder gekozen".

### 6. Waar je erbij kunt
- Artiestpagina, rechtsklik of lang drukken in de artiestenlijst, het menu in Nu speelt, en op de grote foto zelf.
- Instellingen: "Wazige foto's", kleinste eerst; na Bewaar komt vanzelf de volgende.

### 7. Overal meteen goed
Saber, 19-12-2026, op het plan: *"als ik een foto kies of bewerk op gelijk welke platform dat het overal aanpast en vlot
het moet direct overal goed staan, shield niet want dat is niet handig"*.
- Elke keuze, uitsnede en verwijdering gaat naar de pc en vandaar meteen naar elk open toestel, zonder dat het toestel
  de hele catalogus moet ophalen.
- Een nieuwe foto krijgt een nieuwe uitsnede voor alle schermen; een oude uitsnede hoort bij de oude foto.

### 8. Tv
- De Shield toont de foto mee, maar er valt niets te kiezen, te bewerken of te verwijderen.

## Schermen
Gsm (ook liggend), pc, Mac, iPad staand en liggend, Shield. Elk scherm nagetekend met de radio aan.

## Toetsen
- De weg pc → toestel → terug, met een gast zonder eigen plaat, een dode link en een site die de pc weigert.
- De balk op een opgenomen pagina: kiest het origineel, nooit de miniatuur, en zegt niets zolang er niets groots staat.
- Verwijderde foto's komen niet terug, ook niet na een nieuwe zoekronde van de app.
- Een niet-bijgewerkt toestel toont de keuze nog.

## Volgorde
1. Bewaren op de pc + verwijderen + laatste vijf. 2. Het venster met maat en voorvertoning. 3. Google in de app.
4. Wazige foto's en de extra plekken. Het "direct overal" zit in stap 1.
