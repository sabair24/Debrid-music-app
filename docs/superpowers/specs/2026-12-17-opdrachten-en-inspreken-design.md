# Opdrachten en inspreken in "Zeg wat je wil horen"

Goedgekeurd door Saber op 16-12-2026 ("ja doe maar en bouw al ook"): aanpak B, vier versies na elkaar.

## Waarom

Saber typte "download voor mij alane van wes" en kreeg een radio. Hij wil dat de app zulke zinnen begrijpt en doet,
getypt en ingesproken, met precies de mix die hij noemt, en zo goedkoop mogelijk.

## Aanpakken

- **A. Alles zelf herkennen, zonder taalmodel.** Gratis, maar breekt op elke zin die net anders is, en op namen.
- **B. Gemengd (gekozen).** Korte vaste opdrachten ("pauze", "volgende") doet de app zelf. De rest leest het goedkoopste
  model, en dat haalt er alleen artiest, titel, mix en opdracht uit. Wat er bestaat zoekt de app op bij Deezer en iTunes.
- **C. Een groot model dat alles doet, met gereedschap.** Slim, maar tientallen keren duurder, trager, en het kan een mix
  verzinnen.

Bij B kan een verzonnen mix nooit gedownload worden: het model zoekt niets op en kiest niets.

## Sabers keuzes

1. Alle vier de soorten opdrachten: downloaden, afspelen en wachtrij, lijsten en verzamelingen, zones en volume.
2. Geen mix genoemd: de gewone versie, met de andere eronder (één tik voor een extra).
3. Meteen beginnen als het zeker is, met Stop; bij twijfel over naam of mix eerst vragen.
4. Een mix die nergens staat: de andere versies tonen, Saber kiest.
5. Inspreken op gsm, iPad, Mac en Shield; op de pc alleen typen.
6. Het toestel zet spraak om in tekst (gratis).
7. Na het spreken gaat hij vanzelf verder, zo'n anderhalve seconde stilte; de woorden staan live in beeld.
8. Nederlands en Engels, met een knop.
9. De microfoon staat ook op Start, Nu speelt, in de zoekvelden en buiten de app.
10. "Speel X" en je hebt het niet: halen en spelen, op proef.
11. De mix bestaat alleen als mp3: vragen.
12. Boven de honderd nummers: vragen, met het aantal en de grootte.
13. Geen zone genoemd: waar nu muziek speelt, en anders dit toestel.
14. Muziek tijdens het spreken: zachter, en daarna terug.
15. Antwoord: alleen tekst.
16. Radio en lijst uit een zin blijven bij Opus 5; alleen opdrachten gaan naar het goedkope model.

Eigen keuze, aan Saber gemeld: wissen en instellingen veranderen kan niet met een zin.

## Volgorde

1. Downloaden met de juiste mix, getypt.
2. Afspelen, wachtrij, lijsten, zones en volume.
3. Inspreken op gsm, iPad en Mac.
4. De Shield, en de knop buiten de app. De Shield eerst op de tv proberen, en dat apart vragen.

## Versie 1

| Bestand | Wat het doet |
|---|---|
| `lib/opdracht.dart` | De vraag aan het model, het lezen van het antwoord, en of een zin een opdracht, radio of lijst is. |
| `lib/versie_zoeker.dart` | Van naam en titel naar wat er bestaat: zeker, kies een versie, van wie, bedoel je, niets. |
| `lib/nummer_versies.dart` | Deezer en iTunes naast elkaar: welke versies zijn er, welke is de gewone, welke bedoel je. |
| `lib/versie_zeef.dart` | Welk bestand op Soulseek is die versie. |
| `lib/opdracht_werk.dart` | De opdracht uitvoeren; loopt door als het venster dicht is. |
| `lib/ui/opdracht_kaart.dart` | De kaart met de stand, de vraag en de andere versies. |

Het model draait op de pc (`/api/radio`, `op: opdracht`), want daar staat de sleutel. Een toestel leest het antwoord zelf.

### Gemeten op 16 en 17-12-2026

- 41 zinnen kostten samen $0,0067: ongeveer 0,016 cent per opdracht, gemiddeld 1,2 seconde.
- "Alane" heeft zo'n twintig versies. De gewone duurt 219 s en de Todd Terry Radio Mix 220 s: de lengte alleen zegt niets.
- Deezer noemt zeven mixen gewoon "Alane"; iTunes noemt diezelfde zeven bij naam, maar mist de gewone.
- Op Soulseek staan mixen onder eigen namen ("Club Remix", 8:04). Elk bestand wordt tegen alle bekende versies gelegd.
- Zonder artiest is de eerste pas zeker met een voorsprong van 100.000 in Deezers rang. "Stay" en "Vogue" vraagt hij.
- Na het binnenhalen legt de bestaande versiecontrole het bestand naast het Deezer-fragment van precies die mix.
