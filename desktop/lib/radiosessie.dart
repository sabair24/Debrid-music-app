/// Wat een radio heeft opgehaald, en wat daarvan mag blijven.
///
/// **Dit is de gevaarlijkste functie in de app.** [opruimplan] beslist welke bestanden er van je
/// schijf gaan, en wissen heeft geen weg terug. Daarom staat hij hier apart, zonder IO, zonder
/// bibliotheek en zonder netwerk: puur een lijst in en twee lijsten uit, zodat er een toets op kan
/// die elke regel afdwingt in plaats van dat er op het toestel gekeken moet worden.
///
/// Drie regels, en ze zijn allemaal een kant op streng:
///
/// 1. **Alleen wat DEZE radio ophaalde.** Muziek die je zelf verzameld hebt komt hier niet eens in de
///    lijst — zie `Radioplek.doorRadio` en de eigendomstoets in `DownloadManager.haalVoorRadio`.
/// 2. **Bij twijfel blijft het staan.** Een favoriet, een nummer in een afspeellijst, of een nummer
///    dat je bij het afsluiten hebt teruggehaald: die blijven, ook als er een rode duim op staat. Ten
///    onrechte iets bewaren kost schijfruimte; ten onrechte iets wissen kost het nummer.
/// 3. **Zonder oordeel gaat het weg.** Dat is met zoveel woorden gekozen: alleen groen blijft. De
///    radio is een manier om muziek te PROBEREN, en wat je niet hebt aangewezen heb je niet gekozen.
library;

import 'dart:math' as math;

import 'kerst.dart';
import 'oordelen.dart';

/// De naam boven het overzicht van wat je met een zin liet halen (`RadioBesturing.neemOpProef`), zonder radio erbij.
const String kMetZin = 'Met een zin gevraagd';

/// Eén nummer dat deze radio heeft opgehaald.
class Gehaald {
  const Gehaald({
    required this.pad,
    required this.artiest,
    required this.titel,
    this.id,
    this.bytes = 0,
  });

  /// Waar het bestand staat, op de machine die de muziek houdt.
  final String pad;

  /// Het gedeelde id, om het oordeel bij te zoeken. Null als het pad geen id opleverde.
  final String? id;

  final String artiest;
  final String titel;

  /// Hoe groot het is, zodat het overzicht kan zeggen wat er vrijkomt. 0 = onbekend.
  final int bytes;

  Map<String, dynamic> toJson() => {
        'pad': pad,
        'artiest': artiest,
        'titel': titel,
        if (id != null) 'id': id,
        if (bytes > 0) 'bytes': bytes,
      };

  static Gehaald? fromJson(Object? j) {
    if (j is! Map) return null;
    final pad = j['pad'];
    if (pad is! String || pad.isEmpty) return null;
    return Gehaald(
      pad: pad,
      artiest: j['artiest'] is String ? j['artiest'] as String : '',
      titel: j['titel'] is String ? j['titel'] as String : '',
      id: j['id'] is String ? j['id'] as String : null,
      bytes: j['bytes'] is num ? (j['bytes'] as num).toInt() : 0,
    );
  }
}

/// Eén radio, zoals hij een herstart overleeft.
///
/// **Waarom dit op schijf moet.** Je legt je telefoon weg terwijl er een radio loopt. Zonder deze
/// notitie is bij de volgende start niet meer te achterhalen wélke bestanden die radio heeft
/// binnengehaald — en dan blijven ze voor altijd staan zonder dat iemand weet waar ze vandaan komen.
/// Met deze notitie komt het overzicht van gisteren gewoon alsnog.
class RadioSessie {
  RadioSessie(
      {required this.naam,
      required this.begonnenMs,
      List<Gehaald>? gehaald,
      this.opgeruimd = 0,
      this.verzameling,
      Map<String, String>? doelen})
      : gehaald = gehaald ?? [],
        doelen = doelen ?? {};

  /// Waar wat je van deze radio houdt naartoe gaat: een verzameling (verzameling.dart; Saber, 21-11-2026: "Bij de start
  /// van de radio"), of null — je gewone bibliotheek.
  String? verzameling;

  /// Per nummer (op [Gehaald.pad]) een andere bestemming, gekozen bij Houden of meegekomen van een vorige radio. Leeg:
  /// je gewone bibliotheek.
  final Map<String, String> doelen;

  /// Waar [g] naartoe gaat als je het houdt: een verzameling, of null voor je gewone bibliotheek.
  ///
  /// Een kerstnummer altijd naar je kerstverzameling (kerst.dart), ook uit een radio voor "Vocal jazz" — behalve als je
  /// bij Houden zelf iets koos.
  String? doelVan(Gehaald g) {
    final d = doelen[g.pad];
    if (d != null) return d.isEmpty ? null : d;
    if (!isKerstVerzameling(verzameling) && isKerstnummer(g.titel)) return kerstBestemming();
    return verzameling;
  }

  final String naam;
  final int begonnenMs;
  final List<Gehaald> gehaald;

  /// Hoeveel deze radio onderweg al naar de prullenbak bracht (`teOpruimen`): die staan niet meer in [gehaald],
  /// maar horen in de korte melding bij het afsluiten (Saber, 23-10-2026: "Ja, kort tonen wat er gebeurde").
  int opgeruimd;

  bool get leeg => gehaald.isEmpty;

  /// Valt er iets te melden bij het afsluiten: iets om over te beslissen, of iets wat onderweg al opgeruimd is.
  bool get teMelden => !leeg || opgeruimd > 0;

  Map<String, dynamic> toJson() => {
        'naam': naam,
        'begonnenMs': begonnenMs,
        'gehaald': [for (final g in gehaald) g.toJson()],
        if (opgeruimd > 0) 'opgeruimd': opgeruimd,
        if (verzameling != null) 'verzameling': verzameling,
        if (doelen.isNotEmpty) 'doelen': doelen,
      };

  static RadioSessie? fromJson(Object? j) {
    if (j is! Map) return null;
    final lijst = j['gehaald'];
    final uit = <Gehaald>[];
    for (final e in (lijst is List ? lijst : const [])) {
      final g = Gehaald.fromJson(e);
      if (g != null) uit.add(g);
    }
    return RadioSessie(
      naam: j['naam'] is String ? j['naam'] as String : '',
      begonnenMs: j['begonnenMs'] is num ? (j['begonnenMs'] as num).toInt() : 0,
      gehaald: uit,
      opgeruimd: j['opgeruimd'] is num ? (j['opgeruimd'] as num).toInt() : 0,
      verzameling: j['verzameling'] is String && (j['verzameling'] as String).isNotEmpty ? j['verzameling'] as String : null,
      doelen: {
        if (j['doelen'] is Map)
          for (final e in (j['doelen'] as Map).entries)
            if (e.value is String) '${e.key}': e.value as String,
      },
    );
  }
}

/// Wat er blijft en wat er weg mag.
typedef Opruimplan = ({List<Gehaald> blijft, List<Gehaald> weg});

/// Het opruimplan van één radio.
///
/// De verweren staan bewust vóór de rode duim: een nummer dat je favoriet gemaakt hebt of in een
/// afspeellijst hebt gezet, blijft — ook als er ergens ook een duim omlaag op staat. Die twee kunnen
/// alleen samen voorkomen als je van gedachten veranderd bent, en dan is bewaren het antwoord dat
/// terug te draaien is.
///
/// [gered] zijn de paden die je bij het afsluiten hebt teruggehaald met "Toch houden".
Opruimplan opruimplan({
  required List<Gehaald> gehaald,
  Oordeel? Function(Gehaald)? oordeel,
  bool Function(Gehaald)? isFavoriet,
  bool Function(Gehaald)? inAfspeellijst,
  Set<String> gered = const {},
}) {
  final blijft = <Gehaald>[];
  final weg = <Gehaald>[];
  final gezien = <String>{};
  for (final g in gehaald) {
    // Twee keer hetzelfde pad zou het twee keer in het overzicht zetten en, erger, twee keer laten
    // wissen. Dat kan: een haal die mislukte en later alsnog landde staat er twee keer in.
    if (!gezien.add(g.pad)) continue;
    final houden = gered.contains(g.pad) ||
        (isFavoriet?.call(g) ?? false) ||
        (inAfspeellijst?.call(g) ?? false) ||
        oordeel?.call(g) == Oordeel.omhoog;
    (houden ? blijft : weg).add(g);
  }
  return (blijft: blijft, weg: weg);
}

/// Staat [sleutel] nog als spelend of komend nummer in een van [rijen] (elk een rij en de plek van wat speelt)?
///
/// **Waarom (21-11-2026).** Een radio op de Mac, naar de tv verplaatst met zijn rij; daarna vanaf de Mac een nieuwe radio
/// op de tv. Op de Mac sloot de eerste radio af, het overzicht gooide zijn proefnummers weg — en Louis Armstrong, "Can
/// Anyone Explain?", stond nog in de rij van de tv: 404, overgeslagen, en twee minuten later nog eens. Wat er al
/// gespeeld is (vóór [index]) mag weg; wat nog komt niet.
///
/// Met [vooruit] alleen het spelende en de eerste zoveel erna. De kerstwachter (kerstwacht.dart) vraagt het zo: in een
/// geschudde bibliotheek staat alles nog te komen, en dan verhuisde er nooit iets (gemeten op 16-12-2026: een rij van
/// 2041 nummers hield drie kerstnummers vast).
bool staatNogInEenRij(String sleutel, Iterable<({List<String> rij, int index})> rijen, {int? vooruit}) {
  if (sleutel.isEmpty) return false;
  for (final r in rijen) {
    final van = r.index < 0 ? 0 : r.index;
    final tot = vooruit == null ? r.rij.length : math.min(r.rij.length, van + 1 + vooruit);
    for (var i = van; i < tot; i++) {
      if (r.rij[i] == sleutel) return true;
    }
  }
  return false;
}

/// Welk bestand hoort bij [g] — of null als het er niet meer is.
///
/// [eigenPad] en [eigenId] zijn van het nummer dat de bibliotheek op artiest + titel vindt. Dat telt
/// alleen als het HETZELFDE bestand is: hetzelfde pad, of hetzelfde gedeelde id (het is verhuisd).
/// Een ander bestand met dezelfde artiest en titel kan je eigen exemplaar zijn, en dat mag een
/// radio nooit opruimen. Gezien op 26-09-2026: van de 19 regels in het overzicht stonden er 6 al in
/// de prullenbak, en de oude opzoeking op artiest + titel alleen had voor zo'n regel een eigen
/// "I'm on Fire" of "Redemption" kunnen vinden.
///
/// [opAfstand]: de bibliotheek staat op de pc. Dan valt er hier niets te controleren en beslist de
/// pc — die wist alleen paden die hij kent.
String? bestandVanGehaald(
  Gehaald g, {
  String? eigenPad,
  String? eigenId,
  required bool opAfstand,
  required bool Function(String pad) bestaat,
}) {
  if (eigenPad != null && (eigenPad == g.pad || (g.id != null && eigenId == g.id))) {
    return eigenPad;
  }
  if (opAfstand) return g.pad;
  return bestaat(g.pad) ? g.pad : null;
}

/// De korte melding bij het afsluiten als er niets meer te beslissen valt (Saber, 23-10-2026: "Ja, kort tonen wat er
/// gebeurde"): "De radio haalde 40 nummers; 3 gehouden, 37 opgeruimd."
String radioSamenvatting({required int gehouden, required int opgeruimd}) {
  final totaal = gehouden + opgeruimd;
  return 'De radio haalde $totaal ${totaal == 1 ? 'nummer' : 'nummers'}; $gehouden gehouden, $opgeruimd opgeruimd.';
}
