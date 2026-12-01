// Ontbrekende looptijden op een albumpagina aanvullen uit een tweede tracklijst.
//
// Saber, 01-12-2026, bij Drake — Take Care (de LP-tegel): *"bij lp geen minuten allemaal nullen ??"*. De pagina las de
// tracklijst van een Discogs-persing, en die (een Indonesische cd, 32402409) heeft bij geen enkel nummer een lengte.
// Discogs is een verzamelaarsdatabank: wie een persing invoert, mag de tijden weglaten, en bij platen en singles
// gebeurt dat vaak. Deezer kent de lengtes van de digitale uitgave wel.

import 'catalog.dart';
import 'organize.dart';

/// Een staart die niets aan de opname verandert: "(Explicit Version)", "(Clean)", "- 2011 Remaster", "(Album Version)".
/// Geen "Radio Edit" of "Single Version": dat is een kortere opname, en een verkeerde lengte is erger dan geen — de
/// downloadzeef weegt er kopieën op.
final _neutraleStaart = RegExp(
    r'^(?:explicit|clean|album|lp|(?:\d{4}\s+)?re-?master(?:ed)?(?:\s+\d{4})?)(?:\s+version)?$',
    caseSensitive: false);
final _haakje = RegExp(r'\s*[(\[]([^)\]]*)[)\]]');
final _streepStaart = RegExp(r'\s+-\s+([^-]+)$');

/// De sleutel waarop twee titels hetzelfde nummer zijn: zonder gasten, neutrale staart ([_neutraleStaart]),
/// hoofdletters en leestekens. Gemeten op Take Care bij Deezer (01-12-2026): "Headlines (Explicit Version)" is
/// "Headlines", "Crew Love (feat. The Weeknd)" is "Crew Love". "The Motto" en "The Motto (Remix)" blijven er twee.
String lengteSleutel(String titel) {
  var t = zonderFeat(titel);
  final streep = _streepStaart.firstMatch(t);
  if (streep != null && _neutraleStaart.hasMatch(streep.group(1)!.trim())) t = t.substring(0, streep.start);
  t = t.replaceAllMapped(_haakje, (m) => _neutraleStaart.hasMatch(m.group(1)!.trim()) ? '' : ' ${m.group(1)}');
  return normKey(t);
}

/// Woorden die een andere opname noemen. Op plaats ([lengtesAanvullen], stap 2) neemt een nummer nooit de lengte van
/// een bron die er een draagt en hijzelf niet: "Take Care (Radio Edit)" is niet "Take Care".
final _andereOpname = RegExp(
    r'\b(?:edit|remix|mix|live|acoustic|unplugged|instrumental|version|demo|dub|extended|radio|single|reprise)\b');

String _eersteWoord(String sleutel) {
  final i = sleutel.indexOf(' ');
  return i < 0 ? sleutel : sleutel.substring(0, i);
}

/// [tracks] met elke ontbrekende lengte (0) ingevuld uit [bron]. Een lengte die er al staat, blijft staan.
///
/// **1. Op titel** ([lengteSleutel]): elk nummer de eerste nog vrije bron met dezelfde sleutel — niet op plaats, want de
/// tweede lijst is vaak een andere uitgave. Bij Take Care kent Deezer alleen de deluxe, met meer nummers.
///
/// **2. Tussen twee buren.** Wat zo niet koppelt, kijkt naar de nummers ervoor en erna die wél koppelden. Ligt er in
/// de bron precies evenveel tussen, dan op plaats, mits het eerste woord gelijk is en de bron geen andere opname noemt
/// ([_andereOpname]): Discogs "Cameras / Good Ones Go (Interlude)" is Deezer "Cameras / Good Ones Go Interlude
/// (Medley)". En is het één nummer "A / B" tegen een A en een B in de bron, dan samen: Discogs "Marvins Room / Buried
/// Alive (Interlude)" is bij Deezer "Marvins Room" plus "Buried Alive Interlude" (347 + 148 s).
List<CatalogTrack> lengtesAanvullen(List<CatalogTrack> tracks, List<CatalogTrack> bron) {
  final tk =[for (final t in tracks) lengteSleutel(t.title)];
  final bk = [for (final b in bron) lengteSleutel(b.title)];

  final paar = List<int?>.filled(tracks.length, null);
  final bezet = <int>{};
  for (var i = 0; i < tracks.length; i++) {
    for (var j = 0; j < bron.length; j++) {
      if (!bezet.contains(j) && bk[j] == tk[i]) {
        paar[i] = j;
        bezet.add(j);
        break;
      }
    }
  }

  final sec = [for (final t in tracks) t.durationSec];
  for (var i = 0; i < tracks.length; i++) {
    if (sec[i] > 0) continue;
    final j = paar[i];
    if (j != null) {
      sec[i] = bron[j].durationSec;
      continue;
    }
    var p = i - 1;
    while (p >= 0 && paar[p] == null) {
      p--;
    }
    var n = i + 1;
    while (n < tracks.length && paar[n] == null) {
      n++;
    }
    final jp = p < 0 ? -1 : paar[p]!;
    final jn = n >= tracks.length ? bron.length : paar[n]!;
    // Wat in de bron tussen de twee buren ligt en nog vrij is. Kruisen de buren (de bron heeft ze andersom), dan is dat
    // leeg, en wordt er niet geraden.
    final gat = [for (var x = jp + 1; x < jn; x++) if (!bezet.contains(x)) x];
    final gatNummers = n - p - 1;
    if (gat.length == gatNummers) {
      final b = gat[i - p - 1];
      final andere = _andereOpname.allMatches(bk[b]).map((m) => m[0]).toSet()
        ..removeAll(_andereOpname.allMatches(tk[i]).map((m) => m[0]));
      if (_eersteWoord(bk[b]) == _eersteWoord(tk[i]) && andere.isEmpty) sec[i] = bron[b].durationSec;
      continue;
    }
    // "A / B" tegen precies zijn delen in het gat, elk op titel.
    final delen = tracks[i].title.split(' / ');
    if (delen.length > 1 && delen.length == gat.length) {
      var som = 0;
      for (var d = 0; d < delen.length; d++) {
        final b = gat[d];
        if (lengteSleutel(delen[d]) != bk[b] || bron[b].durationSec <= 0) {
          som = 0;
          break;
        }
        som += bron[b].durationSec;
      }
      if (som > 0) sec[i] = som;
    }
  }
  // Niets gevonden: dezelfde lijst, zodat de pagina niet voor niets opnieuw tekent.
  if (![for (var i = 0; i < tracks.length; i++) sec[i] != tracks[i].durationSec].contains(true)) return tracks;
  return [
    for (var i = 0; i < tracks.length; i++)
      sec[i] == tracks[i].durationSec
          ? tracks[i]
          : CatalogTrack(tracks[i].id, tracks[i].title, tracks[i].artist, sec[i], tracks[i].position),
  ];
}

/// Wat [aangevuld] meer weet dan [eigen]: plaats → seconden, alleen waar [eigen] geen lengte had. Voor de ≈-lengtes op
/// een vinylpagina, die niet in de nummers zelf komen.
Map<int, int> schattingen(List<CatalogTrack> eigen, List<CatalogTrack> aangevuld) => {
      for (var i = 0; i < eigen.length && i < aangevuld.length; i++)
        if (eigen[i].durationSec <= 0 && aangevuld[i].durationSec > 0) i: aangevuld[i].durationSec,
    };

/// De lengte zoals een rij hem toont: "3:56", "≈ 3:56" (een cd-lengte op een vinylpagina), of "–" als niemand hem weet —
/// geen "0:00" meer, dat las als een nummer van nul seconden.
String lengteTekst(int seconden, [int? geschat]) {
  String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  if (seconden > 0) return mmss(seconden);
  if (geschat != null && geschat > 0) return '≈ ${mmss(geschat)}';
  return '–';
}

/// Mist er een lengte? Dan is aanvullen het proberen waard.
bool lengtesOntbreken(List<CatalogTrack> tracks) => tracks.any((t) => t.durationSec <= 0);

/// De tracklijst van de eerste bron in [bronnen] die er een geeft, met de plaats van die bron; null als geen enkele.
///
/// Saber, 01-12-2026, bij Drake — Take Care (de tegel in de discografie): *"en andere geen tracklijst, kan toch niet?"*.
/// MusicBrainz en Discogs kenden die plaat allebei, maar de tegel opende alleen via MusicBrainz — en dat gaf om 19:31
/// geen antwoord (HandshakeException). Zo'n mislukking onthoudt de app een uur, dus de pagina bleef een uur leeg terwijl
/// de Discogs-verwijzing er gewoon naast lag. [laad] geeft null of een lege lijst voor "niets hier, vraag de volgende";
/// een fout telt ook zo.
Future<(int, List<CatalogTrack>)?> eersteTracklijst<R>(
    List<R> bronnen, Future<List<CatalogTrack>?> Function(R bron) laad,
    {bool Function()? nogNodig}) async {
  for (var i = 0; i < bronnen.length; i++) {
    if (nogNodig != null && !nogNodig()) return null;
    List<CatalogTrack>? lijst;
    try {
      lijst = await laad(bronnen[i]);
    } catch (_) {
      lijst = null;
    }
    if (lijst != null && lijst.isNotEmpty) return (i, lijst);
  }
  return null;
}
