# Jouw smaak: één smaakprofiel op de pc

Goedgekeurd door Saber op 23-12-2026 ("ja het klopt wel"), met erbij: Michael Jackson is zijn all time favorite, Janet Jackson
hoort hij ook heel graag; muziek van de jaren 70 tot 2010 is super; hij ontdekt graag nieuwe muziek, van nu maar **zeker van
vroeger**; en hij hoort veel variatie in genres.

## Waarom

De app weegt artiesten op speelbeurten. Door Shuffle alles volgen die het aantal nummers (r = 0,95): hij meet de bibliotheek,
niet de smaak. En sinds 01-12-2026 antwoordt Last.fm 403 (fout 33, "Pro Required"), stil.

## Wat telt

| Weegt | Wat |
|---|---|
| Zwaar | zelf aantikken of opzoeken, duim of hartje, veel nummers van die artiest |
| Licht | uitluisteren (ook op speakers en tv), en de Last.fm-geschiedenis 2017–2023 |
| Niet | wegdrukken, downloaden, Houden |

Niets vervaagt in de tijd. Bijsturen: meer ×1,5 · minder ×0,5 · niet gebruiken = 0, per artiest en per hoek (genre of taal).

`gewicht = 1,5·log2(1+nummers) + 2·log2(1+zelf) + 2·log2(1+duimen+hartjes) + 0,5·log2(1+beurten+vroeger)`, maal de bijsturing.
Nagerekend op zijn bibliotheek (23-12): Michael Jackson 1, Janet Jackson 13; Stromae 16→6, Alicia Keys 47→15, Tracy Chapman 95→30.

## Waar

- **Ontdek, Aanbevolen, Nieuwe releases:** zelfde gewicht. De spreiding over hoeken blijft: het profiel versmalt nooit.
  Artiesten van vóór 2000 krijgen in Ontdek extra plaats; Claude krijgt de vraag om minstens de helft van vóór 2000 te noemen.
- **"Zeg wat je wil horen"** (radio uit een zin, AI-lijst): het profiel gaat mee, maar alleen voor wat de zin openlaat.
- **Niet:** shuffle, zoeken, hoe de radio kiest.

## Last.fm eruit

De bewaarde geschiedenis (1000 nummers, 50 artiesten) gaat naar een blijvend bestand op de pc; toestellen halen het daar. Weigert
Last.fm, dan vraagt de app niet verder, gebruikt hij wat er bewaard is, en zegt hij het. Deezer neemt over: "Nieuwe artiesten voor
jou", "Past" → meteen meer, en de bekende nummers die je mist. Een nieuwe artiest krijgt zijn hoek uit zijn genres.

## Scherm "Jouw smaak"

Op elk toestel, vanuit Ontdek en Instellingen: artiesten met een balk en de reden, genres, talen, jaren. − / + / ⊘ bij artiesten,
genres en talen; de jaren alleen om te zien. Geldt overal meteen (gedeelde staat). ⊘ haalt niets uit de bibliotheek.

## Aanpakken

1. **Eén functie `relevantie` met meer gegevens (gekozen):** de drie diensten gebruiken ze al; één plek, één toets.
2. Een aparte dienst met een eigen bestand: twee waarheden naast de gedeelde staat.
3. Claude laten samenvatten: kost geld, en niet na te rekenen.
