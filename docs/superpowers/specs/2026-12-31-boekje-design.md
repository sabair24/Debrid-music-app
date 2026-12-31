# Boekjes die echt bladeren: ontwerp

Datum: 31-12-2026. Status: goedgekeurd door Saber op 31-12-2026 (ophalen zolang de pc aan staat; eigen persing eerst).

## Waarom
Het boekje van een album laadt minutenlang en slaat zelden echt om. Het moet snel openen en voelen als papier: buigen, licht,
glans en schaduw.

## Keuzes van Saber (31-12)
Recht voor je (C); zijdeglans; achtergrondkleur uit de hoes; vlot tempo; gsm rechtop één bladzijde; licht beweegt mee bij
kantelen; papiergeluid en trilling aan, uit te zetten in Instellingen; cd en achterkant van het doosje weglaten; geen boekje =
geen knop; scherpere scans van een andere persing met dezelfde hoes mag; nieuwe albums meteen, de rest 's nachts; op mobiele
data alleen wat bekeken wordt, op wifi buitenshuis alles; knop ook op Nu speelt. Losse pagina's samenvoegen: keuze aan mij.

## Gemeten
- Nu: 1,6 tot 1,8 s per miniatuur, één voor één en twee keer. Zes tegelijk: 13 tot 23 miniaturen in 4,4 tot 6,7 s; het boekje
  van Thriller (9 scans) groot in 4,3 s, de originelen (22,7 MB) in 5,2 s.
- Een dubbele scan van 1200 px is maar 600 px per bladzijde. Uit het origineel (2800 px) wordt het 1400 px, 447 kB per bladzijde.
- Discogs geeft hoogstens 600 px. Van 224 cd's met zeven of meer scans hebben 126 geen enkele dubbele scan.
- Bibliotheek: 1641 albummappen, waarvan 161 met vijf of meer nummers. D: heeft 511 GB vrij.
- De pc slaapt 's nachts (`vooruithalen.dart`), dus alleen 's nachts ophalen zou niet genoeg zijn.

## Aanpak van het tekenen
1. **Eigen raster in Flutter** (gekozen): elk blad is een net van 40 x 10 punten, getekend met `Canvas.drawVertices`, licht en
   schaduw zelf berekend. Werkt op alle toestellen, geen extra pakket. Schaduw is eenvoudiger dan in de proef.
2. Een ingebouwde webpagina met three.js, zoals de proef: precies hetzelfde beeld, maar zwaar op de Shield en extra onderdelen
   op Windows. Afgevallen.
3. Vooraf gemaakte Remotion-filmpjes: kunnen de vinger niet volgen. Afgevallen.

Eerst een meting van aanpak 1 op pc, gsm en Shield. Haalt een toestel geen vloeiend beeld, dan krijgt dat toestel minder punten
en een eenvoudiger schaduw. Pas daarna de rest.

## Samenstellen
- Bladzijde 1 is de voorkant. Een dubbele scan waarvan de rechterhelft op de voorkant lijkt (> 0,8) is de omslag: de linkerhelft
  is de achterkant van het boekje, achteraan.
- Dubbele scans (1,7 tot 2,4 : 1) worden twee bladzijden en beginnen altijd links. Komt dat niet uit, dan ontbreekt er een
  bladzijde en komt er een lege tussen. Losse pagina's (0,75 tot 1,35 : 1) volgen in de volgorde van het archief.
- Cd, doosje, sticker en dubbele voorkant vallen weg. Randen van de scan worden bijgesneden.
- Getest op vier persingen van Thriller: 16, 18, 22 en 24 bladzijden. Bij de losse pagina's van 1982 mist bladzijde 10; de lege
  bladzijde komt dan op 11 terecht. De app kan het gedrukte nummer niet lezen.
- Keuze van de persing: eerst je eigen persing; heeft die geen volledig boekje, dan het volledigste met dezelfde hoes.

## Ophalen en bewaren
- De hoes staat er meteen (die is er al). Zes scans tegelijk, elke scan één keer, bladzijden verschijnen zodra ze er zijn.
- De pc haalt de originelen, snijdt en verkleint tot 1400 px per bladzijde, bewaart ze en deelt ze via een nieuw adres op de
  LAN-server. Gsm, iPad, Mac en Shield vragen ze daar. Is de pc weg, dan haalt het toestel ze zelf, zoals nu.
- Nieuw album: meteen na het toevoegen. De rest: rustig op de achtergrond zolang de pc aan staat, één album tegelijk, met pauzes
  voor MusicBrainz en Discogs. Een album zonder boekje wordt onthouden en na een maand opnieuw geprobeerd.
- Mobiele data: alleen de open bladzijden, kleiner (ongeveer 150 kB). Wifi, ook buitenshuis: het hele boekje.
- Opslag op de pc: geen grens van 100 MB meer; schatting 1 tot 8 GB.

## Bediening
- Pc, Mac, iPad, Shield en gsm liggend: twee bladzijden. Gsm rechtop: één; vegen slaat het blad om en schuift dan door.
- Slepen aan een hoek, tikken links of rechts, pijltjes, afstandsbediening links/rechts. Inzoomen om te lezen blijft.
- Geluid en trilling: één schakelaar in Instellingen, standaard aan. Op de Shield geen geluid door de muziek heen.
- Knop op de albumpagina en op Nu speelt, alleen als er een boekje is.

## Niet
Geen vinylhoezen, geen handmatige volgorde, geen boekje voor singles. Kan later.
