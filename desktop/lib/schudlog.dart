/// Het schudlogboek: elke shuffle van de hele bibliotheek, en wat er daarna met elk nummer gebeurde.
///
/// **Waarom (Saber, 25-10-2026).** *"hou vanaf nu ook een log bij van alle shuffels die ik doe van de hele bibliotheek,
/// dan kunnen we oordelen wat goed gaat en wat niet, of minder goed"* — na "hierna 400 ????", waar de wachtrij in orde
/// bleek (1769 nummers, geen dubbel) en alleen het scherm het venster telde. Over een shuffle oordelen kan alleen met wat
/// er werkelijk in zat en wat je ermee deed.
///
/// **Wat er in staat.** Per shuffle een kop: hoeveel nummers van hoeveel, of er dubbele in zitten, hoeveel nooit
/// gehoord (en hoeveel daarvan vooraan), hoeveel van de eerste honderd ook vooraan stonden bij de vorige shuffle ("niet
/// altijd dezelfde"), hoe vaak dezelfde artiest direct na elkaar komt, en de eerste dertig. Daarna per nummer dat
/// voorbijkomt: gehoord, of na hoeveel overgeslagen. Bij de volgende shuffle een slotregel van de vorige.
///
/// **Waar het landt** beslist [SchudLogboek.schrijf]: op de pc in `schud.log`, op een toestel naar de pc
/// (`/api/diag/schud`, via [SchudZender]) — zo staat alles op één plek.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'organize.dart' show artistKey;
import 'schudvolgorde.dart' show Speelstand, telMeeAlsGespeeld;

/// Vanaf welk deel van de bibliotheek een shuffle "de hele bibliotheek" is: een album of artiest schudden telt niet.
const double kHeleBibliotheek = .9;

/// Hoeveel nummers de kop bij naam noemt.
const int kSchudKopNamen = 30;

/// Over hoeveel nummers vooraan de kop telt en vergelijkt met de vorige shuffle.
const int kSchudVooraan = 100;

/// Over hoeveel nummers de kop telt hoe vaak dezelfde artiest direct na elkaar komt.
const int kSchudNaastElkaar = 500;

/// Is een rij van [n] nummers de hele bibliotheek van [bibliotheek]?
bool isHeleBibliotheek(int n, int bibliotheek) => bibliotheek > 0 && n >= bibliotheek * kHeleBibliotheek;

/// Onder hoeveel nummers "alles wat op dit toestel staat" geen shuffle van alles is: een gsm met drie albums erop.
const int kSchudMinHier = 100;

/// Is een rij van [n] nummers "alles": de hele bibliotheek, of alles wat op dit toestel staat ([hier] nummers).
///
/// **Waarom het tweede (Saber, 11-12-2026).** schud.log stond sinds 05-12 stil, terwijl de gsm elke dag honderd
/// nummers opende. Onderweg op mobiele data schudt "Shuffle alles" alleen wat op de gsm staat (`speelLijst`,
/// `alleenHierOpMobiel`): 2025 van de ~2400, minder dan [kHeleBibliotheek] — dus geen kop en geen regel. Op 11-12 stond
/// de gsm op plek 721 van zo'n rij.
bool isAlles(int n, {required int bibliotheek, int hier = 0}) =>
    isHeleBibliotheek(n, bibliotheek) || (hier >= kSchudMinHier && n >= hier * kHeleBibliotheek);

/// Hoe vaak dezelfde artiest direct na de vorige komt.
int zelfdeArtiestNaElkaar(List<Track> rij) {
  var n = 0;
  for (var i = 1; i < rij.length; i++) {
    if (artistKey(rij[i].artist) == artistKey(rij[i - 1].artist)) n++;
  }
  return n;
}

String _mmss(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

String _datum(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}-${t.month.toString().padLeft(2, '0')}-${t.year} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

class SchudLogboek {
  SchudLogboek(
      {required this.schrijf,
      required this.bibliotheek,
      this.hierStaat,
      this.speelstand,
      this.alAanDeBeurt,
      this.overslaan,
      DateTime Function()? klok})
      : _klok = klok ?? DateTime.now;

  /// Waar de regels heen gaan.
  final void Function(List<String> regels) schrijf;

  /// Hoeveel nummers de bibliotheek op dit toestel heeft.
  final int Function() bibliotheek;

  /// Hoeveel nummers er op dit toestel staan ("Op dit toestel"), voor [isAlles]. Null of 0: alleen de bibliotheek telt.
  final int Function()? hierStaat;

  /// Hoe vaak en wanneer een nummer klonk (voor "nooit gehoord" en de kop).
  final Speelstand? Function(Track t)? speelstand;

  /// Was het deze ronde al aan de beurt (schudvolgorde.dart, "eerst alles één keer")? Voor de kop.
  final bool? Function(Track t)? alAanDeBeurt;

  /// Wat overslaan nog weegt (1 = niet overgeslagen). Voor de kop.
  final double Function(Track t)? overslaan;

  bool _isAlles(int n) => isAlles(n, bibliotheek: bibliotheek(), hier: hierStaat?.call() ?? 0);

  final DateTime Function() _klok;

  /// De shuffle die nu loopt (zijn nummer in het logboek), en bij welke trekking van de speler hij hoort.
  String? _id;
  int? _generatie;
  int _gehoord = 0, _overgeslagen = 0;
  Duration _luistertijd = Duration.zero;
  DateTime? _begon;

  /// Wat er bij de vorige shuffle vooraan stond (in dit proces).
  Set<String> _vorigeVooraan = const {};

  /// Een shuffle die hier verder loopt zonder dat hier geschud werd ([hervat]); zijn kop wacht op het eerste nummer.
  ({List<Track> volgorde, String hoe, int vanaf, int generatie, DateTime op})? _hervat;

  String? get sessie => _id;

  /// Een nieuwe geschudde volgorde. Alleen de hele bibliotheek telt ([isHeleBibliotheek]); de eerste [vanaf] stonden al
  /// vast (het shuffle-icoontje houdt wat al klonk vooraan). [generatie] is de trekking van de speler: nummers die
  /// daarna voorbijkomen ([voorbij]) horen alleen bij deze shuffle als ze dezelfde dragen.
  void geschud(List<Track> volgorde, {required String hoe, int vanaf = 0, required int generatie}) =>
      _kop(volgorde, hoe: hoe, vanaf: vanaf, generatie: generatie, nu: _klok(), verder: false);

  /// Een geschudde volgorde die hier verder speelt zonder dat hier geschud werd: na een herstart van de app (de wachtrij
  /// komt terug), of overgenomen van een ander toestel. Vanaf plek [vanaf] + 1.
  ///
  /// **Waarom (Saber, 26-10-2026).** *"Oe zit het met men shuffle? Log ?"* — hij bediende de Shield met zijn gsm, en
  /// schud.log stond sinds de vorige dag stil. Het logboek volgde alleen een shuffle die in DIT proces begon: na de update
  /// (herstart) en na "Hier verder" op de Shield viel elk nummer buiten de trekking en werd niets geschreven.
  ///
  /// De kop komt pas bij het eerste nummer dat voorbijkomt: elke update start de app opnieuw, en een kop zonder één
  /// nummer eronder zegt niets.
  void hervat(List<Track> volgorde, {required String hoe, int vanaf = 0, required int generatie}) {
    _hervat = _isAlles(volgorde.length)
        ? (volgorde: List.of(volgorde), hoe: hoe, vanaf: vanaf, generatie: generatie, op: _klok())
        : null;
  }

  void _kop(List<Track> volgorde,
      {required String hoe, required int vanaf, required int generatie, required DateTime nu, required bool verder}) {
    _hervat = null;
    final bib = bibliotheek();
    if (!_isAlles(volgorde.length)) return;
    final alleenHier = !isHeleBibliotheek(volgorde.length, bib);
    final regels = <String>[if (_id != null) _slot(nu)];
    _id = (nu.millisecondsSinceEpoch ~/ 1000).toRadixString(36);
    _generatie = generatie;
    _gehoord = _overgeslagen = 0;
    _luistertijd = Duration.zero;
    _begon = nu;

    final staart = volgorde.sublist(vanaf.clamp(0, volgorde.length));
    final uniek = {for (final t in staart) t.path}.length;
    bool nooit(Track t) => (speelstand?.call(t)?.aantal ?? 0) <= 0;
    final vooraan = staart.take(kSchudVooraan).toList();
    final vooraanPaden = {for (final t in vooraan) t.path};
    // Een vervolg is geen nieuwe trekking: niet vergelijken met de vorige, en de volgende shuffle vergelijkt niet ermee.
    final overlap = verder || _vorigeVooraan.isEmpty ? null : vooraanPaden.intersection(_vorigeVooraan).length;
    if (!verder) _vorigeVooraan = vooraanPaden;
    regels.add([
      'SCHUD ${_datum(nu)} #$_id ($hoe): ${volgorde.length} van $bib nummers in de bibliotheek'
          '${alleenHier ? ' (alles wat op dit toestel staat)' : ''}',
      if (verder) 'verder vanaf plek ${vanaf + 1}' else if (vanaf > 0) 'de eerste $vanaf blijven staan',
      '$uniek verschillend, ${staart.length - uniek} dubbel',
      'nooit gehoord ${staart.where(nooit).length} (in de eerste ${vooraan.length}: ${vooraan.where(nooit).length})',
      if (!verder)
        overlap == null
            ? 'eerste shuffle sinds de start'
            : 'van de eerste ${vooraan.length} stonden er $overlap ook vooraan bij de vorige shuffle',
      'zelfde artiest direct na elkaar in de eerste $kSchudNaastElkaar: '
          '${zelfdeArtiestNaElkaar(staart.take(kSchudNaastElkaar).toList())}',
      ?_ronde(staart, vooraan),
      ?_overslaan(staart, vooraan),
    ].join(' · '));
    // Bij een vervolg op de plek in de wachtrij, zoals de regels per nummer eronder.
    final eerst = verder ? vanaf : 0;
    regels.add('  #$_id ${verder ? 'volgende' : 'eerste'} $kSchudKopNamen: ${[
      for (var i = 0; i < staart.length && i < kSchudKopNamen; i++)
        '${eerst + i + 1}. ${_naam(staart[i])} ${_stand(staart[i], nu)}',
    ].join(' · ')}');
    schrijf(regels);
  }

  /// Een nummer is voorbij: [geluisterd] lang gehoord, op [plek] van [lengte], en hoorde bij trekking [generatie]. Alleen
  /// als het bij de lopende shuffle hoort.
  void voorbij(Track t,
      {required int plek,
      required int lengte,
      required bool shuffle,
      required int generatie,
      required Duration geluisterd,
      Duration? duur,
      String? waarom,
      bool zelf = false}) {
    final h = _hervat;
    if (h != null && shuffle && generatie == h.generatie) {
      _kop(h.volgorde, hoe: h.hoe, vanaf: h.vanaf, generatie: h.generatie, nu: h.op, verder: true);
    }
    if (_id == null || !shuffle || generatie != _generatie || !_isAlles(lengte)) return;
    final gehoord = telMeeAlsGespeeld(geluisterd: geluisterd, duur: duur);
    if (gehoord) {
      _gehoord++;
    } else {
      _overgeslagen++;
    }
    _luistertijd += geluisterd;
    final van = duur != null && duur > Duration.zero ? ' van ${_mmss(duur)}' : '';
    schrijf([
      // Waarom, als het niet je eigen tik in de app was (PlayerStore.verderOmdat): een knop buiten de app, een nummer dat
      // ophield, geen pc. Saber, 30-11-2026: "Daarnet skipte men song le Lien zomaar".
      // "(zelf gekozen)": aangetikt of in de rij gezet, niet door de shuffle getrokken — telt niet als overslaan.
      '  #$_id ${plek + 1}/$lengte ${_naam(t)}${zelf ? ' (zelf gekozen)' : ''}: ${gehoord ? 'gehoord ${_mmss(geluisterd)}$van' : 'overgeslagen na ${_mmss(geluisterd)}$van'}'
          '${waarom == null ? '' : ' — $waarom'}',
    ]);
  }

  String _slot(DateTime nu) {
    final samen = _gehoord + _overgeslagen;
    final deel = samen == 0 ? 0 : (_overgeslagen * 100 / samen).round();
    final duurde = _begon == null ? '' : ', ${nu.difference(_begon!).inMinutes} min';
    return '  #$_id klaar: $samen nummers voorbij, $_gehoord gehoord, $_overgeslagen overgeslagen ($deel %), '
        '${_luistertijd.inMinutes} min geluisterd$duurde';
  }

  String _naam(Track t) => '${t.artist} — ${t.title}';

  /// "ronde: 640 nog niet aan de beurt (in de eerste 100: 100)" — of null zonder ronde. Zo staat in het logboek of "eerst
  /// alles één keer" doet wat het zegt: zolang er genoeg over is, moet het tweede getal de eerste honderd zijn.
  String? _ronde(List<Track> staart, List<Track> vooraan) {
    final f = alAanDeBeurt;
    if (f == null) return null;
    var bekend = false;
    bool nog(Track t) {
      final a = f(t);
      if (a != null) bekend = true;
      return a != true;
    }

    final over = staart.where(nog).length;
    if (!bekend) return null;
    return 'ronde: $over nog niet aan de beurt (in de eerste ${vooraan.length}: ${vooraan.where(nog).length})';
  }

  /// "overgeslagen en daarom later: 380 (in de eerste 100: 4)" — of null als niets overgeslagen telt.
  String? _overslaan(List<Track> staart, List<Track> vooraan) {
    final f = overslaan;
    if (f == null) return null;
    bool later(Track t) => f(t) < 1;
    final n = staart.where(later).length;
    if (n == 0) return null;
    return 'overgeslagen en daarom later: $n (in de eerste ${vooraan.length}: ${vooraan.where(later).length})';
  }

  String _stand(Track t, DateTime nu) {
    final s = speelstand?.call(t);
    if (s == null || s.aantal <= 0) return '[nooit]';
    final dagen = s.laatstMs <= 0 ? null : nu.difference(DateTime.fromMillisecondsSinceEpoch(s.laatstMs)).inDays;
    return '[${s.aantal}×${dagen == null ? '' : ', $dagen d'}]';
  }
}

/// Stuurt de regels van een toestel in bundels naar de pc: na vijf seconden, of meteen bij veel. Mislukt het (geen pc),
/// dan blijven ze bewaard en gaat het een minuut later opnieuw. Hoogstens [kSchudWachtrij] regels: wat er langer niet weg
/// kan, valt vooraan af.
class SchudZender {
  /// [bewaar]: waar wat nog niet bij de pc is op het toestel blijft staan (Saber, 26-10-2026: "Ik heb vandaag op de gsm
  /// verschillende keer gesnuffeld" — en er stond niets van in schud.log). Onderweg weigerde de pc de regels (de deur
  /// liet `/api/diag/schud` niet door), en wat hier in het geheugen wachtte, was weg zodra de app dichtging.
  SchudZender(this.stuur, {this.bewaar}) {
    final f = bewaar;
    if (f == null) return;
    try {
      if (f.existsSync()) {
        final j = jsonDecode(f.readAsStringSync());
        if (j is List) _wacht.addAll([for (final x in j) '$x']);
      }
    } catch (_) {/* een kapot bestand: dan begint hij leeg */}
    if (_wacht.isNotEmpty) _klok = Timer(kSchudBundel, _verstuur);
  }

  final Future<void> Function(List<String> regels) stuur;
  final File? bewaar;
  final _wacht = <String>[];
  Timer? _klok;
  bool _bezig = false;

  void voegToe(List<String> regels) {
    _wacht.addAll(regels);
    if (_wacht.length > kSchudWachtrij) _wacht.removeRange(0, _wacht.length - kSchudWachtrij);
    _bewaar();
    _klok ??= Timer(kSchudBundel, _verstuur);
  }

  void _bewaar() {
    final f = bewaar;
    if (f == null) return;
    try {
      if (_wacht.isEmpty) {
        if (f.existsSync()) f.deleteSync();
      } else {
        f.writeAsStringSync(jsonEncode(_wacht));
      }
    } catch (_) {/* niet bewaard: dan blijft het tot de app dichtgaat */}
  }

  Future<void> _verstuur() async {
    _klok = null;
    if (_bezig || _wacht.isEmpty) return;
    _bezig = true;
    final deze = List.of(_wacht.take(kSchudPerZending));
    try {
      await stuur(deze);
      _wacht.removeRange(0, deze.length);
      _bewaar();
      if (_wacht.isNotEmpty) _klok ??= Timer(kSchudBundel, _verstuur);
    } catch (_) {
      _klok ??= Timer(kSchudOpnieuw, _verstuur);
    } finally {
      _bezig = false;
    }
  }

  /// Wat er nog niet bij de pc is.
  int get wachtend => _wacht.length;

  void dispose() => _klok?.cancel();
}

const kSchudBundel = Duration(seconds: 5);
const kSchudOpnieuw = Duration(minutes: 1);
const kSchudWachtrij = 2000;
const kSchudPerZending = 200;

/// Hoe groot schud.log op de pc mag worden: genoeg voor weken luisteren (een nummer is één regel, een shuffle een paar
/// kilobyte), om over te kunnen oordelen.
const kSchudLogBytes = 4 * 1024 * 1024;
