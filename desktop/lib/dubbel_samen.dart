/// Twee aparte nummers die dezelfde opname zijn, samenvoegen tot één.
///
/// Saber, 29-12-2026: *"kijk ook ondertussen of ik geen dubbele liedjes heb of potentiele dubbele liedjes, ik heb het
/// niet
/// over dubbele (versies)"*. Op klank vergeleken stonden er 33 opnames twee keer apart in de bibliotheek, elk onder een
/// andere titel of plaat: "One, Two Step" en "1, 2 Step (feat. Missy Elliott) (Main)". Op naam vindt de app die niet.
///
/// * Het dubbele bestand gaat naar `_dubbel`, nooit weg: na 30 dagen naar de prullenbak (dubbel_opruimer.dart).
/// * Heeft het een soort die het blijvende nummer nog niet had (de vinyl van Boombastic), dan gaat die er als versie
///   bij.
/// * **Dit is niet "verwijderen".** Dat betekent bij Saber "ik wil dit liedje niet" (verwijderen.dart), en dan haalt
///   niets
///   het nog terug. Hier blijft het liedje.
///
/// Wat dezelfde opname is, zegt de aanroeper: hier wordt niets geraden.
library;

import 'dart:io';

import 'audioformaten.dart' show isVerliesvrij, soortVan;
import 'draaitafel.dart' show Draaisoort;
import 'draaitafel_meter.dart' show draaiVan;
import 'flac_tags.dart' show readFlacTags;
import 'kopiesoort.dart';
import 'organize.dart' show pruneVacated, verplaatsZonderKopie;
import 'versie_opbergen.dart' show hangVersieAan, soortVanBestand;
import 'versies.dart';

/// [klaar]: het staat zoals gevraagd. [verslag]: per bestand wat ermee gebeurde (of zou gebeuren), of waarom niet.
typedef Samenuitslag = ({bool klaar, List<String> verslag});

String _naam(String pad) => pad.split(RegExp(r'[\\/]')).last;

/// Is het bestand op [pad] in cd-kwaliteit: verliesvrij, 16 bit en 44,1 kHz? Ook als niemand het ooit een soort gaf.
bool _isCdKop(String pad) {
  final kop = isVerliesvrij(soortVan(pad)) ? readFlacTags(File(pad)) : null;
  return kop != null && kop.bitsPerSample == 16 && kop.sampleRate == 44100;
}

/// [weg] opgaan laten in [houden]: allebei een nummer van de bibliotheek, dezelfde opname. [wortel]: de muziekmap.
///
/// Speelt een van de bestanden van [weg] ([inGebruik]), of houdt iets het open, dan blijft het staan en is het niet
/// klaar;
/// een volgende keer lukt het alsnog. [droog]: alleen zeggen wat er zou gebeuren.
Future<Samenuitslag> voegDubbelSamen({
  required String houden,
  required String weg,
  required String dubbel,
  required String wortel,
  bool Function(String pad)? inGebruik,
  bool droog = false,
}) async {
  final verslag = <String>[];
  Samenuitslag nee(String waarom) => (klaar: false, verslag: verslag..add(waarom));
  if (houden.toLowerCase() == weg.toLowerCase()) return nee('dat is hetzelfde bestand');
  if (!File(houden).existsSync()) return nee('het blijvende nummer staat er niet: ${_naam(houden)}');
  if (!File(weg).existsSync()) return nee('het dubbele nummer staat er niet: ${_naam(weg)}');
  if (versies.isVersie(houden) || versies.isVersie(weg)) return nee('een van de twee is een versie, geen nummer');

  final groep = versies.groep(weg);
  final mee = versies.versiesVan(weg);
  final alles = [for (final v in mee) v.pad, weg];
  if (inGebruik != null && alles.any(inGebruik)) return nee('het speelt nu: ${_naam(weg)}');

  // Wat het blijvende nummer al heeft. Een 16/44,1 zonder bekende soort telt als de cd: anders kwam er een tweede bij.
  final ankerSoort = soortVoor(houden)?.soort ?? versies.groep(houden)?.soort ?? soortVanBestand(houden, houden);
  final eigen = versies.versiesVan(houden);
  final heeft = <Kopiesoort>{?ankerSoort, for (final v in eigen) v.soort};
  final cd = [houden, for (final v in eigen) v.pad].where(_isCdKop).firstOrNull;
  if (cd != null) heeft.add(Kopiesoort.cd);

  // Het nummer zelf: zijn soort is niet altijd bekend. "B1.Joe Le Taxi" (32/176,4) had er geen, en kwam van een plaat —
  // dat zegt alleen de draaitafelproef, tegen de cd van het blijvende nummer.
  var wegSoort = soortVoor(weg)?.soort ?? groep?.soort;
  final meet = draaiVan;
  if (wegSoort == null && cd != null && meet != null && !heeft.contains(Kopiesoort.vinyl) && !_isCdKop(weg)) {
    try {
      if ((await meet(cd, weg))?.soort == Draaisoort.plaat) wegSoort = Kopiesoort.vinyl;
    } catch (_) {
      /* geen proef: dan beslist zijn kop */
    }
  }
  wegSoort ??= soortVanBestand(weg, weg);

  // Eerst de versies, dan het nummer: zo is zijn groep leeg tegen de tijd dat hij gaat.
  final stappen = <({String pad, Kopiesoort? soort, String persing, String bron})>[
    for (final v in mee) (pad: v.pad, soort: v.soort, persing: v.persing, bron: v.bron),
    (pad: weg, soort: wegSoort, persing: groep?.persing ?? '', bron: ''),
  ];
  for (final s in stappen) {
    if (!File(s.pad).existsSync()) {
      if (!droog) versies.verwijder(s.pad);
      continue;
    }
    final soort = s.soort;
    if (soort != null && heeft.add(soort)) {
      verslag.add('${_naam(s.pad)}: gaat erbij als ${soort.naam}');
      if (droog) continue;
      final at = await hangVersieAan(
        File(s.pad),
        houden,
        soort,
        persing: s.persing,
        bron: s.bron.isEmpty ? 'was een apart nummer' : s.bron,
        ankerSoort: ankerSoort,
      );
      if (at == null) return nee('${_naam(s.pad)} zit vast en bleef staan');
    } else {
      verslag.add('${_naam(s.pad)}: naar _dubbel');
      if (droog) continue;
      final at = await _opzij(s.pad, dubbel);
      if (at == null) return nee('${_naam(s.pad)} zit vast en bleef staan');
    }
    try {
      await pruneVacated(File(s.pad).parent.path, wortel);
    } catch (_) {
      /* een lege map is geen reden om te stoppen */
    }
  }
  return (klaar: true, verslag: verslag);
}

/// [pad] naar [dubbel], onder een vrije naam, alleen door hernoemen ([verplaatsZonderKopie]): met een kopie zou het
/// origineel blijven staan als iets het openhoudt. Null: het zit vast.
Future<String?> _opzij(String pad, String dubbel) async {
  final naam = _naam(pad);
  await Directory(dubbel).create(recursive: true);
  var doel = File('$dubbel${Platform.pathSeparator}$naam');
  for (var n = 2; await doel.exists(); n++) {
    doel = File('$dubbel${Platform.pathSeparator}($n) $naam');
  }
  return verplaatsZonderKopie(File(pad), doel);
}
