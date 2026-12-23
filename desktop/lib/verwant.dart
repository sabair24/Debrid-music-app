/// Wat Deezer overneemt nu Last.fm dicht is (fout 33 sinds 01-12-2026; Saber, 23-12-2026: "Zonder Last.fm verder"): "Past" en
/// het ontdekken in de radio, en de rij "Nieuwe artiesten voor jou". Zonder sleutel, dus op elk toestel.
library;

import 'dart:math' as math;

import 'catalog.dart' show CatalogArtist;
import 'lastfm_geschiedenis.dart' show nieuweArtiestenVoorJou;
import 'organize.dart' show artistKey;
import 'radiokeuze.dart' show Uitvoering, nooitOpRadio, uitvoeringVan;
import 'recommend.dart' show RecTrack;
import 'smaak.dart' show Sturing;
import 'smaak_overzicht.dart' show SmaakArtiest;

/// Uit zoveel van zijn bekendste nummers kiest de app er per verwante artiest één.
const int kVerwantDiepte = 12;

/// Eén nummer van elk van de artiesten die Deezer bij [artiest] vindt passen, de meest verwante eerst, hoogstens [hoeveel].
/// Welk nummer is toeval uit zijn [kVerwantDiepte] bekendste: zo geeft dezelfde artiest een volgende keer iets anders.
/// Wat niet antwoordt, valt weg.
Future<List<RecTrack>> verwanteNummers(
  String artiest, {
  required Future<({int id, String naam, List<({int id, String naam})> verwant})?> Function(String artiest) bron,
  required Future<List<RecTrack>> Function(int id, String naam, int limit) toppers,
  int hoeveel = 16,
  math.Random? toeval,
}) async {
  final r = toeval ?? math.Random();
  final wie = (await bron(artiest))?.verwant.take(hoeveel).toList() ?? const [];
  final uit = <RecTrack>[];
  // Vier tegelijk, zoals de rest van de app bij Deezer.
  for (var i = 0; i < wie.length; i += 4) {
    final lijsten = await Future.wait([
      for (final v in wie.skip(i).take(4))
        toppers(v.id, v.naam, kVerwantDiepte).catchError((Object _) => const <RecTrack>[]),
    ]);
    for (final l in lijsten) {
      final goed = [
        for (final t in l)
          if (!nooitOpRadio(t.title) && uitvoeringVan(t.title) != Uitvoering.bewerking) t,
      ];
      if (goed.isNotEmpty) uit.add(goed[r.nextInt(goed.length)]);
    }
  }
  return uit;
}

/// Vanaf wie de app vandaag nieuwe artiesten zoekt: [aantal] uit je [uit] liefste, elke dag anderen. Altijd dezelfde acht gaf
/// altijd dezelfde rij; ontdekken moet blijven (Saber, 23-12-2026).
List<String> smaakAnkers(List<SmaakArtiest> artiesten, {required DateTime dag, int aantal = 8, int uit = 32}) {
  final top = [for (final a in artiesten) if (a.sturing != Sturing.niet) a.naam].take(uit).toList()
    ..shuffle(math.Random(dag.year * 10000 + dag.month * 100 + dag.day));
  return top.take(aantal).toList();
}

/// De rij "Nieuwe artiesten voor jou" uit wat Deezer bij elk anker verwant noemt (dichtst eerst), zonder wie je al hebt
/// ([jouw], als `artiestSleutel`). Wie bij meer ankers terugkomt, staat hoger.
List<CatalogArtist> nieuweArtiesten(Map<String, List<CatalogArtist>> verwant, {required Set<String> jouw, int max = 15}) {
  final op = {for (final l in verwant.values) for (final a in l) artistKey(a.name): a};
  return [
    for (final n in nieuweArtiestenVoorJou({
      for (final e in verwant.entries)
        e.key: [for (final (i, a) in e.value.indexed) (naam: a.name, maat: 1 - i / (2 * math.max(1, e.value.length)))],
    }, jouwArtiesten: jouw, max: max))
      if (op[artistKey(n.naam)] case final a?) a,
  ];
}
