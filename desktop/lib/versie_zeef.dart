/// Welk bestand op Soulseek is precies deze versie?
///
/// **Gemeten op 17-12-2026, "wes alane": 394 bestanden, 245 namen.** Bijna elke mix staat er in FLAC, en niemand noemt
/// hem zoals de catalogus. "Alane (Todd Terry's Club Remix Full Version)" heet bij de een "Todd Terry's Full Club
/// Version", bij de ander "Club Remix - Full Version" (zonder naam, want de map heet al "Todd Terry Remixes"), bij een
/// derde "Alane Todd Terrys club remix Full version - [FLAC, 2.0, 958 kbps]". De gewone zeef (`kandidatenzeef.dart`)
/// vergelijkt met één titel en liet daar weinig van over.
///
/// Hier is de vraag omgedraaid: alle versies zijn bekend ([NummerVersies]), dus per bestand: welke ervan is dit? Alleen
/// wie op de gevraagde uitkomt, telt. Zo valt "Club Remix" van 8:06 op de lange van Todd Terry en die van 3:37 op de
/// korte, en hoort "Radio Version" (Welenga, de gewone) niet bij "Radio Mix" (Todd Terry), al duren ze even lang.
library;

import 'dart:isolate';

import 'kandidatenzeef.dart' show zeefKandidatenNu;
import 'nummer_versies.dart';
import 'organize.dart' show baseName, fileWords, normKey, soulseekQuery;
import 'radiokeuze.dart' show artiestDelenTekst, basisTitel, vouw;
import 'soulseek.dart' show SoulseekFile;
import 'versie_woorden.dart';

/// Verder dan dit van de bekende lengte is het een andere opname (zoals `binnenLengteMarge`).
const int kVersieMarge = 12;

/// Zo dicht moet de lengte liggen als de naam alleen de soort noemt ("Club Remix") en niet van wie.
const int kVersieKrap = 4;

/// De zoekvragen voor [v], de smalste eerst. Zonder de naam van de remixer zit een zeldzame mix verstopt tussen de
/// honderden kopieën van de gewone versie; met die naam mis je wie hem niet noemt. Levert de eerste niets op, dan de
/// tweede.
List<String> zoekvragenVanVersie(NummerVersie v) {
  final gewoon = soulseekQuery(v.artiest, basisTekst(v.titel), album: v.album);
  if (v.gewoon || v.naamloos) return [gewoon];
  // Een woord met een apostrof telt niet mee: de een schrijft "Terry's", de ander "Terrys".
  final ruw = vouw(rechteTekens('${v.merk} ${v.met}').toLowerCase()).replaceAll(RegExp(r"\S+'\S*"), ' ');
  final al = gewoon.split(' ').toSet();
  final namen = <String>[], soorten = <String>[];
  for (final w in ruw.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
    if (w.length < 3 || kZwakkeVersiewoorden.contains(w) || al.contains(w)) continue;
    // "A Cappella" is één soort, in twee woorden.
    if (RegExp(r'^cap+ell?a$').hasMatch(w)) continue;
    final lijst = sterkeWoorden(w).any(kVersieSoorten.contains) ? soorten : namen;
    if (!lijst.contains(w)) lijst.add(w);
  }
  final erbij = namen.isNotEmpty ? namen.take(2) : soorten.take(1);
  return [if (erbij.isNotEmpty) [gewoon, ...erbij].join(' '), gewoon];
}

/// De bestanden uit [files] die [v] zijn, buiten de tekendraad als het er veel zijn.
Future<List<SoulseekFile>> zeefVersie(List<SoulseekFile> files, NummerVersie v, NummerVersies alle) =>
    files.length < 300 ? Future.value(zeefVersieNu(files, v, alle)) : Isolate.run(() => zeefVersieNu(files, v, alle));

/// Dezelfde zeef, zonder isolate.
///
/// De gewone versie gaat door de zeef van de albumpagina (`kandidatenzeef.dart`): die kent de gewone namen, en weigert
/// al alles met een versie erin.
List<SoulseekFile> zeefVersieNu(List<SoulseekFile> files, NummerVersie v, NummerVersies alle) {
  if (v.gewoon) {
    return zeefKandidatenNu(files, titel: v.titel, seconden: v.seconden, artiest: v.artiest, album: v.album);
  }
  final h = VersieHerkenner([...alle.alle, ...alle.familie, v]);
  return [for (final f in files) if (f.isAudio && h.klopt(v, f.filename, f.durationSec)) f];
}

/// Herkent bij een bestandsnaam welke versie het is.
class VersieHerkenner {
  VersieHerkenner(Iterable<NummerVersie> versies)
      : _versies = [
          for (final v in versies)
            if (!v.naamloos) (v: v, woorden: sterkeWoorden('${v.merk} ${v.met}'), mix: mixWoord.hasMatch(v.merk))
        ] {
    for (final x in _versies) {
      _bekend.addAll(x.woorden);
    }
    _bekend.addAll(kVersieSoorten);
  }

  final List<({NummerVersie v, Set<String> woorden, bool mix})> _versies;
  final Set<String> _bekend = {};

  /// Is het bestand op [pad], [seconden] lang, precies versie [v]?
  bool klopt(NummerVersie v, String pad, int? seconden) {
    final naam = baseName(pad);
    if (djMix.hasMatch(naam) || RegExp(r'\[mixed\]', caseSensitive: false).hasMatch(pad)) return false;
    // De titel in de naam, en een van de artiesten ergens in het pad.
    final woorden = fileWords(naam);
    final titel = fileWords('${basisTekst(v.titel)}.x');
    if (titel.isEmpty || !woorden.containsAll(titel)) return false;
    final padWoorden = fileWords('${pad.replaceAll(RegExp(r'[\\/]'), ' ')}.x');
    if (!artiestDelenTekst(v.artiest).any((a) => padWoorden.containsAll(fileWords('$a.x')))) return false;
    final s = seconden ?? 0;
    final telt = s > 0 && v.seconden > 0;
    if (telt && (s - v.seconden).abs() > kVersieMarge) return false;
    if (v.naamloos) return telt && (s - v.seconden).abs() <= kVersieKrap;

    // Wat het bestand over zijn versie zegt: de bekende woorden die niet bij de titel of de artiest horen.
    final eigen = {...titel, ...fileWords('${v.artiest}.x')};
    final erbij = {
      for (final w in sterkeWoorden(naam.replaceAll(RegExp(r'\.[a-z0-9]{2,4}$', caseSensitive: false), '')))
        if (_bekendWoord(w) case final b? when !eigen.contains(w)) b
    };
    // Een gast of mede-artiest staat ook bij [eigen] als hij in [v] zit; voor de vergelijking telt hij aan beide
    // kanten.
    final wil = {for (final w in sterkeWoorden('${v.merk} ${v.met}')) if (!eigen.contains(w)) w};
    final zegtMix = mixWoord.hasMatch(naam);
    if (wil.isEmpty) {
      // Alleen een andere artiest erbij ("Robin Schulz & Wes"): die moet genoemd zijn, of de lengte moet hem verraden.
      if (erbij.isNotEmpty || (zegtMix && !_nepMix.hasMatch(naam))) return false;
      return sterkeWoorden(v.met).every((w) => bevatWoord(padWoorden, w)) ||
          (telt && (s - v.seconden).abs() <= kVersieKrap);
    }
    if (erbij.isEmpty) return false;
    if (erbij.length == wil.length && erbij.containsAll(wil)) return true;
    // Minder woorden dan de catalogus ("Club Remix", in de map van Todd Terry): dan moet de lengte het afmaken, en mag
    // geen andere versie even goed passen.
    if (!telt || !wil.containsAll(erbij)) return false;
    final naamGenoemd = erbij.any((w) => !kVersieSoorten.contains(w));
    if (!naamGenoemd && zegtMix != mixWoord.hasMatch(v.merk)) return false;
    final afstand = (s - v.seconden).abs();
    if (afstand > kVersieKrap) return false;
    for (final x in _versies) {
      if (identical(x.v, v) || x.v.titel == v.titel || !x.woorden.containsAll(erbij) || x.v.seconden <= 0) continue;
      if (!naamGenoemd && x.mix != zegtMix) continue;
      if ((s - x.v.seconden).abs() <= afstand) return false;
    }
    return true;
  }

  String? _bekendWoord(String w) {
    if (_bekend.contains(w)) return w;
    for (final b in _bekend) {
      if (bijnaZelfdeWoord(w, b)) return b;
    }
    return null;
  }

  static final _nepMix = RegExp(r'\b(original|album|main) mix\b', caseSensitive: false);
}

/// De titel zonder alles tussen haakjes of achter een streepje.
String basisTekst(String titel) {
  final kaal = titel.replaceAll(RegExp(r'[\(\[].*$'), '').replaceAll(RegExp(r'\s+-\s+.*$'), '').trim();
  return kaal.isEmpty ? basisTitel(titel) : kaal;
}

/// Zoveel van de woorden van de langste titel moeten kloppen: vier van de zes bij "Never leave me this way" tegenover
/// "Don't leave me this way" ("don't" telt als twee).
const double kTitelLijkt = 0.6;

/// De woorden van een sleutel ([normKey], `artistKey`).
List<String> sleutelWoorden(String s) => [for (final w in s.split(' ')) if (w.isNotEmpty) w];

/// Lijken deze titels op elkaar? Woord voor woord, los van de volgorde.
bool titelLijkt(String a, String b) {
  final x = sleutelWoorden(normKey(basisTekst(a))), y = sleutelWoorden(normKey(basisTekst(b)));
  if (x.isEmpty || y.isEmpty) return false;
  final over = [...y];
  var zelfde = 0;
  for (final w in x) {
    final i = over.indexWhere((v) => bijnaZelfdeWoord(w, v));
    if (i < 0) continue;
    over.removeAt(i);
    zelfde++;
  }
  return zelfde / (x.length > y.length ? x.length : y.length) >= kTitelLijkt;
}
