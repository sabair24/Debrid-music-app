/// Rechtzettingen van de soort, van buitenaf: een bestand dat de app verkeerd indeelde, met zijn echte soort.
///
/// Saber, 01-12-2026, bij Janet Jackson — "Control": drie "vinyls" die geen plaat waren (*"B, c en d"*). Voor
/// "What Have You Done for Me Lately" vinden de regels het zelf (TIDAL-sporen in de tags, [tidalDownloadUitTags]). Voor
/// "Nasty" en "When I Think of You" niet: alleen Picard noemde ze vinyl (`MEDIA=12" Vinyl`), het geluid zegt digitaal
/// (een fade-out tot −92 dB, geen toerental van een plaat), en ze lopen 0,4 % anders dan je TIDAL-cd — een andere,
/// oudere master. Een algemene regel daarvoor wilde hij niet (a): een echte plaat die volledig ontruist werd, zou haar
/// label verliezen. Dus per bestand, in `soort_rechtzetting.json` in de app-map:
///
/// ```json
/// {"D:\\…\\Control (vinyl)\\02 - Nasty.flac": {"s": "cd", "md5": "…", "voorrang": true, "waarom": "…"}}
/// ```
///
/// * `s`: de echte soort (studio, cd, vinyl). Geldt als door jou gekozen ([zetSoort] met `gekozen`): geen regel zet
///   hem later terug.
/// * `md5`: de MD5 uit de STREAMINFO van het bestand. Een ander bestand op dat pad krijgt de rechtzetting niet.
/// * `voorrang`: binnen zijn soort zit hij als eerste, zoals het nummer zelf: een andere kopie van die soort moet
///   bewezen beter zijn om te blijven. Saber: *"een echte vinyl of cd rip is nog altijd anders dan tidal"* — en je
///   TIDAL-cd van Control is dezelfde master als je studio 24/96.
/// * `waarom`: voor het logboek.
///
/// [eenPerSoort] (versie_opbergen.dart) past ze bij de start toe; wat toegepast is, of niet meer klopt, wordt gewist.
library;

import 'dart:convert';
import 'dart:io';

import 'kopiesoort.dart' show Kopiesoort, kopiesoortUit;

/// Een rechtzetting voor één bestand.
typedef Rechtzetting = ({Kopiesoort soort, String md5, bool voorrang, String waarom});

/// De sleutel voor [pad]: zonder verschil tussen / en \, en tussen hoofd- en kleine letters (Windows).
String rechtzetSleutel(String pad) => pad.replaceAll('\\', '/').toLowerCase();

/// De rechtzettingen in [bestand], per [rechtzetSleutel]. Leeg als het er niet is of niet te lezen is; een regel zonder
/// geldige soort telt niet.
Map<String, Rechtzetting> leesRechtzettingen(String bestand) {
  final uit = <String, Rechtzetting>{};
  try {
    final f = File(bestand);
    if (!f.existsSync()) return uit;
    final j = jsonDecode(f.readAsStringSync());
    if (j is! Map) return uit;
    for (final e in j.entries) {
      final w = e.value;
      if (w is! Map) continue;
      final soort = kopiesoortUit(w['s']);
      if (soort == null) continue;
      uit[rechtzetSleutel('${e.key}')] = (
        soort: soort,
        md5: w['md5'] is String ? (w['md5'] as String).toLowerCase() : '',
        voorrang: w['voorrang'] == true,
        waarom: w['waarom'] is String ? w['waarom'] as String : '',
      );
    }
  } catch (_) {/* kapot bestand: niets rechtzetten */}
  return uit;
}

/// Haalt [paden] uit [bestand]; is er niets meer over, dan verdwijnt het bestand.
Future<void> wisRechtzettingen(String bestand, Iterable<String> paden) async {
  final weg = {for (final p in paden) rechtzetSleutel(p)};
  if (weg.isEmpty) return;
  try {
    final f = File(bestand);
    if (!f.existsSync()) return;
    final j = jsonDecode(await f.readAsString());
    if (j is! Map) return;
    final rest = {
      for (final e in j.entries)
        if (!weg.contains(rechtzetSleutel('${e.key}'))) '${e.key}': e.value,
    };
    if (rest.isEmpty) {
      await f.delete();
    } else {
      final tmp = File('$bestand.tmp');
      await tmp.writeAsString(const JsonEncoder.withIndent(' ').convert(rest));
      await tmp.rename(bestand);
    }
  } catch (_) {/* dan de volgende start opnieuw: toepassen is herhaalbaar */}
}
