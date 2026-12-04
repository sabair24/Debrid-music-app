// Twijfelgevallen: een kopie die bewezen beter klinkt, maar waarvan de vingerafdruk twijfelt of het dezelfde opname is.
//
// Gemeten in de nacht van 24 op 25-10-2026 (scratchpad vingervergelijk.js, dezelfde som als `similarity()`): dezelfde
// plaat scoort soms ver onder de grens van 0,90 — Daft Punk, "Nightvision" als vinyl 0,72 en 0,86 tegen de cd, Michael
// Jackson, "Girl Don't Take Your Love From Me" als digitale 24/192 0,87 — terwijl een live-opname of een ander nummer op
// 0,52 tot 0,57 blijft. Tot dan werd zo'n kopie weggegooid als "een andere opname". Saber koos: niet vanzelf vervangen,
// niet weggooien, maar aanbieden — een label "twijfel" bij het nummer op de albumpagina, met beluisteren, vervangen of
// weggooien, en bewaren tot hij kiest, zonder einde.
//
// Op de pc staat de lijst in `twijfel.json`, de kopieën in de map [twijfelMap] onder de downloadmap (de bibliotheek slaat
// die over). Een toestel krijgt per nummer alleen [TwijfelInfo] mee met de catalogus, en luistert via `/kandidaat/<id>`.
//
// **Klaargezet** (Saber, 25-10-2026): dezelfde lijst draagt ook de kopie die je zelf vroeg — "Download in cd-kwaliteit"
// en de andere twee ([Twijfelgeval.soort]). Die vervangt niets vanzelf: hij staat klaar met het label "cd klaar", je
// luistert (A/B op dezelfde seconde), en houdt hem of gooit hem weg. Eén kandidaat per nummer: een gevraagde kopie
// neemt de plaats in van een twijfelgeval van de app.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'fingerprint.dart' show maybeSameRecordingScore;
import 'kopiesoort.dart';
import 'soortjacht.dart' show kVinylLengteSpeling;

/// De map onder de downloadmap waar twijfelkopieën wachten. Geen deel van de bibliotheek.
const String twijfelMap = '_twijfel';

/// Vanaf hier is een kopie die bewezen beter klinkt een twijfelgeval in plaats van "een andere opname". De laagste
/// gemeten score van dezelfde plaat was 0,719 (Nightvision, vinyl); de hoogste van een live-opname 0,571.
const double kTwijfelVanaf = 0.70;

/// Wat de vingerafdruk zegt over twee kopieën.
enum Opnameoordeel {
  /// Dezelfde opname: [maybeSameRecordingScore] of hoger.
  zelfde,

  /// Tussen [kTwijfelVanaf] en [maybeSameRecordingScore]: misschien dezelfde, misschien niet.
  twijfel,

  /// Onder [kTwijfelVanaf]: een andere opname (live, een ander nummer).
  andere,

  /// Niet te zeggen (geen fpcalc, niet te lezen).
  onbekend,
}

Opnameoordeel opnameOordeel(double? score) => score == null
    ? Opnameoordeel.onbekend
    : score >= maybeSameRecordingScore
        ? Opnameoordeel.zelfde
        : score >= kTwijfelVanaf
            ? Opnameoordeel.twijfel
            : Opnameoordeel.andere;

/// Wat een toestel en de albumpagina over een twijfelgeval weten. Geen pad: dat blijft op de pc. [soort]: een kopie
/// die je zelf vroeg ("studio", "cd", "vinyl"), null voor een twijfelgeval van de app.
/// [luid]: de luidheid van de kopie ([Luidheidsmeting.toJson]), voor een eerlijke A/B; null als hij niet gemeten is.
typedef TwijfelInfo = ({
  String id,
  String bron,
  double score,
  String kwaliteit,
  String ext,
  String? soort,
  Map<String, dynamic>? luid,
});

/// Moet er bij deze klaargezette kopie "misschien een andere opname" staan? Ja onder [maybeSameRecordingScore] — en
/// ook zonder meting (score 0: geen fpcalc), want dan is er niets nagekeken.
bool misschienAndereOpname(double score) => score < maybeSameRecordingScore;

/// Vanaf welke vingerafdruk een cd naast je nummer een andere MASTERING van dezelfde opname mag zijn ([cdAlsVersieGoed]).
const double kCdMasteringVanaf = 0.80;

/// Hoeveel seconden zo'n cd hoogstens langer of korter mag zijn dan je nummer.
const int kCdMasteringLengte = 3;

/// Mag een cd stil als versie blijven naast je nummer — de cd-jacht, of een cd die terugkomt uit _dubbel? Zeker dezelfde
/// opname ([maybeSameRecordingScore]), of een andere mastering: vanaf [kCdMasteringVanaf] en even lang (hoogstens
/// [kCdMasteringLengte] s verschil). Gemeten 05-11-2026: een cd naast een geremasterde studio (24/88,2–24/192 van een oud
/// nummer) scoort 0,80–0,88 — Wicked Game 0,83, Don't You 0,86, Babacar 0,88 — en een live- of remixversie onder 0,70,
/// met een andere lengte. Saber: *"Bewaren vanaf 0,80, lengte ±3 s"*. Zonder bekende lengte alleen de zekere.
bool cdAlsVersieGoed(double score, {int? lengte, int? seconden}) {
  if (!misschienAndereOpname(score)) return true;
  if (score < kCdMasteringVanaf || lengte == null || seconden == null) return false;
  return (lengte - seconden).abs() <= kCdMasteringLengte;
}

/// Mag een vinyl van de vinyljacht stil als versie blijven naast je nummer? Zoals [cdAlsVersieGoed], met de speling van
/// een plaat: die draait vaak een paar seconden langer ([kVinylLengteSpeling]). Zeker dezelfde opname, of een andere
/// mastering vanaf [kCdMasteringVanaf]; zonder bekende lengte alleen de zekere.
bool vinylAlsVersieGoed(double score, {int? lengte, int? seconden}) {
  if (!misschienAndereOpname(score)) return true;
  if (score < kCdMasteringVanaf || lengte == null || seconden == null) return false;
  return (lengte - seconden).abs() <= kVinylLengteSpeling;
}

/// Mag een gevraagde kopie van [soort] meteen blijven, zonder eerst te luisteren? Alleen een cd (Saber, 26-10-2026: "cd
/// kwaliteit is altijd e"), en alleen als de vingerafdruk zeker dezelfde opname zegt. Studio en vinyl verschillen per
/// bron; die kies je zelf.
bool cdMeteenHouden(Kopiesoort soort, double score) => soort == Kopiesoort.cd && !misschienAndereOpname(score);

/// Eén twijfelgeval.
class Twijfelgeval {
  /// Ondoorzichtig, voor `/kandidaat/<id>.<ext>` en de opdrachten van een toestel.
  final String id;

  /// Het nummer in de bibliotheek waar dit een kandidaat voor is.
  final String pad;

  /// Het bewaarde bestand in [twijfelMap].
  final String kandidaat;

  /// Waar hij vandaan kwam: "Soulseek emmaphore", "TIDAL 77686343", "torrent …".
  final String bron;

  /// De vingerafdruk tegen jouw kopie.
  final double score;

  /// "FLAC 24/96".
  final String kwaliteit;

  final int ms;

  /// Grootte in bytes: zo komt een weggegooide kandidaat niet terug ([Twijfellijst.afgewezen]).
  final int grootte;

  /// De tags waarmee hij wordt opgeborgen als je kiest voor vervangen (`TrackTags.toJson`).
  final Map<String, dynamic>? gezag;

  /// Gevraagd als studio, cd of vinyl (klaargezet), of null: een twijfelgeval van de app.
  final Kopiesoort? soort;

  /// Waar hij vandaan kwam als pad (bij de uploader, in de torrent): wat hem tot vinyl maakt ([kopiesoortVan]).
  final String? bronpad;

  /// De luidheid van de kopie (`Luidheidsmeting.toJson`), gemeten bij het klaarzetten: A/B even luid.
  final Map<String, dynamic>? luid;

  /// De controlesom van de samples uit de FLAC-kop, of null: wat je weggooit komt zo ook niet terug als dezelfde opname
  /// bij een andere uploader (andere tags, dus een andere grootte) — zie [Twijfellijst.afgewezenGeluid].
  final String? md5;

  /// Gevonden door de cd-jacht ([Soortvraag.vanzelf]), niet door jou gevraagd: hij wordt nooit "jouw keuze" (de app blijft
  /// daarna ook naar betere zoeken, Saber 05-11-2026: "wel nog betere versies zoeken").
  final bool vanzelf;

  const Twijfelgeval({
    required this.id,
    required this.pad,
    required this.kandidaat,
    required this.bron,
    required this.score,
    required this.kwaliteit,
    required this.ms,
    required this.grootte,
    this.gezag,
    this.soort,
    this.bronpad,
    this.luid,
    this.md5,
    this.vanzelf = false,
  });

  /// Je vroeg hem zelf (klaargezet), en hij is dus geen twijfel van de app.
  bool get gevraagd => soort != null;

  String get ext {
    final naam = kandidaat.replaceAll('\\', '/').split('/').last;
    final punt = naam.lastIndexOf('.');
    return punt < 0 ? 'flac' : naam.substring(punt + 1).toLowerCase();
  }

  TwijfelInfo get info =>
      (id: id, bron: bron, score: score, kwaliteit: kwaliteit, ext: ext, soort: soort?.naam, luid: luid);

  Map<String, dynamic> toJson() => {
        'id': id,
        'pad': pad,
        'kandidaat': kandidaat,
        'bron': bron,
        'score': score,
        'kwaliteit': kwaliteit,
        'ms': ms,
        'grootte': grootte,
        if (gezag != null) 'gezag': gezag,
        if (soort != null) 'soort': soort!.naam,
        if (bronpad != null) 'bronpad': bronpad,
        if (luid != null) 'luid': luid,
        if (md5 != null) 'md5': md5,
        if (vanzelf) 'vanzelf': true,
      };

  static Twijfelgeval? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], pad = j['pad'], kandidaat = j['kandidaat'];
    if (id is! String || pad is! String || kandidaat is! String) return null;
    return Twijfelgeval(
      id: id,
      pad: pad,
      kandidaat: kandidaat,
      bron: '${j['bron'] ?? ''}',
      score: (j['score'] as num?)?.toDouble() ?? 0,
      kwaliteit: '${j['kwaliteit'] ?? ''}',
      ms: (j['ms'] as num?)?.toInt() ?? 0,
      grootte: (j['grootte'] as num?)?.toInt() ?? 0,
      gezag: j['gezag'] is Map ? Map<String, dynamic>.from(j['gezag'] as Map) : null,
      soort: kopiesoortUit(j['soort']),
      bronpad: j['bronpad'] is String ? j['bronpad'] as String : null,
      luid: j['luid'] is Map ? Map<String, dynamic>.from(j['luid'] as Map) : null,
      md5: j['md5'] is String ? j['md5'] as String : null,
      vanzelf: j['vanzelf'] == true,
    );
  }
}

String _sleutel(String pad) => pad.replaceAll('\\', '/').toLowerCase();

/// Een nummer los van zijn map: artiest en titel, klein en zonder leestekens.
String twijfelNummer(String artiest, String titel) {
  String k(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9À-ɏ]'), '');
  return '${k(artiest)}|${k(titel)}';
}

String _genoegDeel(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9À-ɏ]'), '');

/// De sleutel van een artiest voor "Genoeg" ([GenoegStand]).
String genoegArtiest(String artiest) => _genoegDeel(artiest);

/// De sleutel van een plaat voor "Genoeg": wiens plaat het is (de albumartiest) en de titel.
String genoegPlaat(String artiest, String album) => '${_genoegDeel(artiest)}|${_genoegDeel(album)}';

/// Voor welke platen en artiesten Kiezen niets meer vraagt (Saber, 28-11-2026: "het moet eens stoppen" — met een knop
/// "Genoeg" op de albumpagina en de artiestpagina). De jacht zoekt daar wel door, maar neemt alleen nog stil een bewezen
/// betere kopie van dezelfde opname; een twijfelkopie wordt niet meer voorgelegd.
class GenoegStand {
  const GenoegStand({this.platen = const {}, this.artiesten = const {}});
  final Set<String> platen;
  final Set<String> artiesten;

  bool artiest(String naam) => naam.isNotEmpty && artiesten.contains(genoegArtiest(naam));
  bool plaat(String artiest, String album) => album.isNotEmpty && platen.contains(genoegPlaat(artiest, album));

  /// Geldt "Genoeg" voor een nummer van [artiest] op [album] (van [albumArtiest])?
  bool voorNummer({required String artiest, String? albumArtiest, required String album}) =>
      this.artiest(artiest) ||
      (albumArtiest != null && this.artiest(albumArtiest)) ||
      plaat(albumArtiest ?? artiest, album) ||
      plaat(artiest, album);

  Map<String, dynamic> toJson() => {'platen': platen.toList(), 'artiesten': artiesten.toList()};
  static GenoegStand fromJson(Object? j) {
    if (j is! Map) return const GenoegStand();
    Set<String> lijst(Object? x) => {for (final s in (x is List ? x : const [])) if (s is String && s.isNotEmpty) s};
    return GenoegStand(platen: lijst(j['platen']), artiesten: lijst(j['artiesten']));
  }
}

/// Wat de pc over "Genoeg" zegt, op elk toestel (op de pc gevuld door [Twijfellijst], op een toestel door
/// `/api/genoeg`).
final ValueNotifier<GenoegStand> genoegVanPc = ValueNotifier<GenoegStand>(const GenoegStand());

/// Mag een twijfelkopie van soort [kandidaat] nog voorgelegd worden? Alleen als het een soort is die je voor dat nummer
/// nog niet hebt: niet die van het nummer zelf ([anker]) en niet die van een van zijn versies (Saber, 28-11-2026:
/// "Alleen een soort die ik mis" — heb je al cd, studio en vinyl, dan nooit). Een kopie zonder soort (niet verliesvrij)
/// nooit.
bool soortOntbreekt(Kopiesoort? kandidaat, Kopiesoort? anker, Iterable<Kopiesoort?> versies) =>
    kandidaat != null && kandidaat != anker && !versies.contains(kandidaat);

// ── Wat de albumpagina leest ────────────────────────────────────────────────────────────────────
// Op de pc gevuld door [Twijfellijst], op een toestel door de catalogus ([zetTwijfelVanPc]) — zoals `gemeten()`.

final Map<String, TwijfelInfo> _info = {};

/// Gaat omhoog bij elke wijziging: de catalogus luistert ernaar (een twijfelgeval verandert geen enkel nummer), en de
/// albumpagina ook.
final ValueNotifier<int> twijfelUitgave = ValueNotifier<int>(0);

/// Het twijfelgeval voor het nummer op [pad], of null.
TwijfelInfo? twijfelVoor(String pad) => _info[_sleutel(pad)];

/// Een melding op een toestel: er staat een kopie klaar die je vroeg ("cd klaar: …"). Niet bij de eerste catalogus van
/// de pc — dan zou elk klaargezet nummer zich bij het opstarten melden.
final ValueNotifier<String?> klaarVanPc = ValueNotifier<String?>(null);
bool _catalogusGelezen = false;

/// De eerste catalogus van de pc is verwerkt ([zetTwijfelVanPc] meldt vanaf nu een nieuwe klaargezette kopie).
void twijfelsVanPcGelezen() => _catalogusGelezen = true;

/// Wat de pc over [pad] zegt, op een toestel. Null wist. [naam]: "artiest — titel", voor de melding.
void zetTwijfelVanPc(String pad, TwijfelInfo? info, {String? naam}) {
  final k = _sleutel(pad);
  final oud = _info[k];
  if (info == null) {
    if (_info.remove(k) != null) twijfelUitgave.value++;
    return;
  }
  if (oud?.id == info.id) return;
  _info[k] = info;
  twijfelUitgave.value++;
  if (_catalogusGelezen && info.soort != null) {
    klaarVanPc.value = '${info.soort} klaar: ${naam ?? pad.split(RegExp(r'[/\\]')).last}';
  }
}

/// De twijfelgevallen van de pc, op schijf.
class Twijfellijst {
  Twijfellijst(this._bestand);
  final String _bestand;

  final Map<String, Twijfelgeval> _perPad = {};

  /// Per nummer de groottes van kandidaten die je weggooide: die komen niet terug.
  final Map<String, Set<int>> _nee = {};

  /// De nummers ([twijfelNummer]) waarvoor je in Kiezen al koos (Bewaren of Vervangen): die vraagt de app nooit meer
  /// iets (Saber, 28-11-2026, na Thriller: "gaat de hunt nu stoppen ?").
  final Set<String> _gekozen = {};
  bool _gekozenGelezen = false;

  /// Stond er nog geen lijst van keuzes in het bestand (de eerste keer met deze versie)? Dan neemt main.dart de keuzes
  /// uit downloads.log over ([neemKeuzesUitLog]).
  bool get keuzesNogNooitBewaard => !_gekozenGelezen;

  bool gekozen(String artiest, String titel) => _gekozen.contains(twijfelNummer(artiest, titel));

  void onthoudGekozen(String artiest, String titel) {
    if (artiest.isEmpty || titel.isEmpty) return;
    _gekozen.add(twijfelNummer(artiest, titel));
    _gekozenGelezen = true;
  }

  /// De keuzes uit `downloads.log` ("\"Artiest — Titel\": twijfelkopie bewaard als versie" of "… twijfelkopie gekozen"):
  /// zo telt wat je vóór deze versie koos (Thriller, 28-11-2026 om 08:25) ook. Hoeveel er nieuw bij kwamen.
  int neemKeuzesUitLog(String tekst) {
    var n = 0;
    for (final m in RegExp(r'"([^"\n]+?) — ([^"\n]+?)": (?:twijfelkopie|studio-kopie|cd-kopie|vinyl-kopie) (?:bewaard als versie|gekozen)')
        .allMatches(tekst)) {
      if (_gekozen.add(twijfelNummer(m[1]!, m[2]!))) n++;
    }
    _gekozenGelezen = true;
    return n;
  }

  Set<String> _genoegPlaten = {};
  Set<String> _genoegArtiesten = {};

  GenoegStand get genoeg => GenoegStand(platen: {..._genoegPlaten}, artiesten: {..._genoegArtiesten});

  /// "Genoeg" voor [artiest] (met [album]: alleen die plaat) aan of uit.
  void zetGenoeg({required String artiest, String? album, required bool aan}) {
    final doel = album == null ? _genoegArtiesten : _genoegPlaten;
    final k = album == null ? genoegArtiest(artiest) : genoegPlaat(artiest, album);
    if (aan) {
      doel.add(k);
    } else {
      doel.remove(k);
    }
    genoegVanPc.value = genoeg;
  }

  Iterable<Twijfelgeval> get alle => _perPad.values;

  Twijfelgeval? van(String pad) => _perPad[_sleutel(pad)];

  Twijfelgeval? metId(String id) => _perPad.values.where((g) => g.id == id).firstOrNull;

  bool afgewezen(String pad, int grootte) => _nee[_sleutel(pad)]?.contains(grootte) ?? false;

  /// De groottes van wat je voor dit nummer weggooide: die komen niet terug (ook niet als klaargezette kopie).
  Set<int> afgewezenGroottes(String pad) => {...?_nee[_sleutel(pad)]};

  void zet(Twijfelgeval g) {
    _perPad[_sleutel(g.pad)] = g;
    _info[_sleutel(g.pad)] = g.info;
    twijfelUitgave.value++;
  }

  /// Per nummer (artiest en titel, [twijfelNummer]) de controlesommen van de samples van wat je weggooide: dezelfde
  /// opname bij een andere uploader komt niet terug, en ook niet als het nummer intussen in een andere map staat
  /// (Saber, 05-11-2026: "bij klaar om te kiezen komen vaak dezelfde liedjes steeds terug").
  final Map<String, Set<String>> _neeGeluid = {};

  bool afgewezenGeluid(String artiest, String titel, String md5) =>
      _neeGeluid[twijfelNummer(artiest, titel)]?.contains(md5) ?? false;

  /// Dezelfde opname als iets wat al eens bij je stond en verloor (12-11-2026): komt niet terug, ook niet als `_dubbel`
  /// na 30 dagen geleegd is.
  void onthoudNeeGeluid(String artiest, String titel, String md5) =>
      (_neeGeluid[twijfelNummer(artiest, titel)] ??= {}).add(md5);

  /// Weg uit de lijst; met [nee] komt een kandidaat van dezelfde grootte niet terug, en (met een controlesom en tags)
  /// dezelfde opname ook niet ([afgewezenGeluid]).
  Twijfelgeval? verwijder(String pad, {bool nee = false}) {
    final g = _perPad.remove(_sleutel(pad));
    if (g == null) return null;
    _info.remove(_sleutel(pad));
    if (nee) (_nee[_sleutel(pad)] ??= {}).add(g.grootte);
    final md5 = g.md5, gezag = g.gezag;
    if (nee && md5 != null && gezag != null) {
      (_neeGeluid[twijfelNummer('${gezag['artist'] ?? ''}', '${gezag['title'] ?? ''}')] ??= {}).add(md5);
    }
    twijfelUitgave.value++;
    return g;
  }

  Future<void> laad() async {
    try {
      final f = File(_bestand);
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      for (final x in (j['gevallen'] as List? ?? const [])) {
        final g = Twijfelgeval.fromJson(x);
        if (g == null) continue;
        _perPad[_sleutel(g.pad)] = g;
        _info[_sleutel(g.pad)] = g.info;
      }
      final nee = j['nee'];
      if (nee is Map) {
        for (final e in nee.entries) {
          _nee['${e.key}'] = {for (final x in (e.value is List ? e.value as List : const [])) if (x is num) x.toInt()};
        }
      }
      final gekozen = j['gekozen'];
      if (gekozen is List) {
        _gekozen.addAll([for (final x in gekozen) if (x is String) x]);
        _gekozenGelezen = true;
      }
      final g = GenoegStand.fromJson(j['genoeg']);
      _genoegPlaten = {...g.platen};
      _genoegArtiesten = {...g.artiesten};
      genoegVanPc.value = genoeg;
      final geluid = j['neeGeluid'];
      if (geluid is Map) {
        for (final e in geluid.entries) {
          _neeGeluid['${e.key}'] = {for (final x in (e.value is List ? e.value as List : const [])) if (x is String) x};
        }
      }
      twijfelUitgave.value++;
    } catch (_) {/* een kapotte lijst begint leeg; de kopieën blijven in de map staan */}
  }

  Future<void> bewaar() async {
    try {
      final tmp = File('$_bestand.tmp');
      await tmp.writeAsString(jsonEncode({
        'versie': 1,
        'gevallen': [for (final g in _perPad.values) g.toJson()],
        'nee': {for (final e in _nee.entries) e.key: e.value.toList()},
        'neeGeluid': {for (final e in _neeGeluid.entries) e.key: e.value.toList()},
        if (_gekozenGelezen) 'gekozen': _gekozen.toList(),
        'genoeg': genoeg.toJson(),
      }));
      await tmp.rename(_bestand);
    } catch (_) {/* volgende keer opnieuw */}
  }
}
