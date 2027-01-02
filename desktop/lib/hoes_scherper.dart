/// De hoes die je al hebt, zo scherp als hij bestaat.
///
/// Saber, 02-01-2027, toen MAYHEM van 700 naar 3000 punten ging: *"wow wat een verschil, het is waarschijnlijk nog bij heel veel
/// andere albums zo, ik wil altijd de beste !!! de app moet dat automatisch doen"*. Gemeten die dag op 1740 albums: 433 hoezen
/// onder de 700 punten, en maar 33 boven de 1400. Deezer geeft nooit meer dan 1200; bij Apple staat vaak dezelfde hoes op 1400
/// tot 3000.
///
/// **Alleen hetzelfde beeld.** Een hoes wordt vervangen door precies dezelfde, groter. Zo kan er nooit een verkeerde hoes
/// komen, en blijft wat je zelf koos jouw keuze. Lijkt een grotere er alleen op, dan kiest Saber zelf ([HoesKeuze]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'beeldmaat.dart';
import 'enrichment.dart' show CoverEnricher;
import 'models.dart';
import 'organize.dart' show normKey;

/// Zo groot wordt een hoes hoogstens opgehaald: even hoog als het grootste scherm waar ze op komt (een iPad is 2064 hoog).
const kHoesTot = 2000;

/// Vanaf hier valt er niets meer te winnen.
const kHoesKlaar = 1900;

/// Zoveel keer groter moet ze zijn.
const _scheelt = 1.15;
const _hoogstens = 5;
const _opnieuwNa = Duration(days: 180);
const _storingenOpRij = 3;

typedef AppleAlbum = ({int id, String artiest, String titel, String hoes});

/// De albums uit een antwoord van `itunes.apple.com/search?entity=album`.
List<AppleAlbum> appleAlbums(Map<String, dynamic>? j) {
  final l = j?['results'];
  if (l is! List) return const [];
  return [
    for (final r in l)
      if (r is Map && r['collectionId'] is int && r['artworkUrl100'] is String)
        (
          id: r['collectionId'] as int,
          artiest: '${r['artistName'] ?? ''}',
          titel: '${r['collectionName'] ?? ''}',
          hoes: r['artworkUrl100'] as String,
        ),
  ];
}

/// Apple maakt elke maat; groter dan het origineel wordt ze nooit.
String appleHoes(String url, int maat) => url.replaceFirst(RegExp(r'/\d+x\d+bb(?=\.\w+$)'), '/${maat}x${maat}bb');

final _haakjes = RegExp(r'\s*[(\[][^)\]]*[)\]]');
String _kaal(String s) => normKey(s.replaceAll(_haakjes, ''));

/// Welke albums de moeite zijn om te bekijken. Ruim op naam: het beeld beslist.
List<AppleAlbum> appleKandidaten(List<AppleAlbum> lijst, String artiest, String titel) {
  final a = normKey(artiest), t = normKey(titel), kaal = _kaal(titel);
  bool past(String x, String y) => x.isNotEmpty && y.isNotEmpty && (x.contains(y) || y.contains(x));
  final goed = [
    for (final x in lijst)
      if (past(normKey(x.artiest), a) && past(_kaal(x.titel), kaal)) x,
  ];
  int rang(AppleAlbum x) => normKey(x.titel) == t
      ? 0
      : _kaal(x.titel) == kaal
          ? 1
          : 2;
  final volgorde = {for (final (i, x) in goed.indexed) x: i};
  goed.sort((x, y) => rang(x) != rang(y) ? rang(x) - rang(y) : volgorde[x]! - volgorde[y]!);
  return goed.take(_hoogstens).toList();
}

/// Hoe gelijk twee hoezen zijn. [tekening]: 1 is gelijk. [kleur]: hoeveel elke kleur gemiddeld scheelt, van 0 tot 255. [ergste]: het
/// vakje dat het meest scheelt, met licht en contrast gelijkgetrokken: een sticker, een ander opschrift.
typedef HoesGelijkenis = ({double tekening, double kleur, double ergste});

const _grof = 32, _fijn = 96, _vak = 8;

/// Null als een van de twee geen beeld is.
HoesGelijkenis? hoesGelijkenis(Uint8List a, Uint8List b) {
  final x = _lees(a), y = _lees(b);
  if (x == null || y == null) return null;
  final (gx, gy) = (_raster(x, _grof), _raster(y, _grof));
  var som = 0.0;
  for (var i = 0; i < gx.length; i++) {
    som += (gx[i] - gy[i]).abs();
  }
  return (tekening: _verband(gx, gy), kleur: som / gx.length, ergste: _ergsteVak(_grijs(_raster(x, _fijn)), _grijs(_raster(y, _fijn))));
}

/// Gemeten op 191 paren van jouw hoezen en die van Apple (02-01-2027). Echt dezelfde: bijna altijd een tekening boven .99 en een
/// ergste vakje onder 27. Bijna dezelfde: Gigi Perez met en zonder vlieger .978, "limited edition" erop 38, een ander opschrift 49,
/// een sticker 71. Liever een hoes gemist dan een andere uitgave getoond.
bool zelfdeBeeld(HoesGelijkenis? g) => g != null && g.tekening >= .99 && g.kleur <= 12 && g.ergste <= 28;

/// Dezelfde hoes, maar niet precies: een eigen scan naast die van Apple, andere kleuren, een andere uitsnede, een sticker. De grotere
/// is dan niet altijd de mooiste (Alabina kreeg streepjes, Khaled werd donkerder), dus daar kiest Saber zelf (02-01-2027). Gemeten op
/// dezelfde 191 paren: vanaf .80 is het nog hetzelfde ontwerp.
bool lijktErop(HoesGelijkenis? g) => g != null && g.tekening >= .8;

/// Een grotere hoes die op de jouwe lijkt, en wacht tot jij kiest.
class HoesKeuze {
  const HoesKeuze(
      {required this.sleutel,
      required this.artiest,
      required this.titel,
      required this.merk,
      required this.maat,
      required this.url,
      required this.groot});

  /// Het album ([HoesScherper.sleutelVan]), en het merk van de hoes die het toen had.
  final String sleutel, artiest, titel, merk;

  /// Zoals Apple haar noemt; op maat met [appleHoes].
  final String url;
  final int maat, groot;

  Map<String, dynamic> toJson() => {'k': sleutel, 'a': artiest, 't': titel, 'h': merk, 'm': maat, 'u': url, 'g': groot};

  static HoesKeuze? uit(Object? j) => switch (j) {
        {
          'k': final String k,
          'a': final String a,
          't': final String t,
          'h': final String h,
          'm': final int m,
          'u': final String u,
          'g': final int g
        } =>
          HoesKeuze(sleutel: k, artiest: a, titel: t, merk: h, maat: m, url: u, groot: g),
        _ => null,
      };
}

img.Image? _lees(Uint8List b) {
  try {
    final im = img.decodeImage(b);
    return im == null || im.width < _fijn || im.height < _fijn ? null : im.convert(numChannels: 3);
  } catch (_) {
    return null;
  }
}

List<double> _raster(img.Image im, int z) => [
      for (final p in img.copyResize(im, width: z, height: z, interpolation: img.Interpolation.average)) ...[
        p.r.toDouble(),
        p.g.toDouble(),
        p.b.toDouble(),
      ],
    ];

List<double> _grijs(List<double> l) => [for (var i = 0; i < l.length; i += 3) l[i] * .3 + l[i + 1] * .59 + l[i + 2] * .11];

double _ergsteVak(List<double> a, List<double> b) {
  final ma = a.reduce((x, y) => x + y) / a.length, mb = b.reduce((x, y) => x + y) / b.length;
  var ab = 0.0, aa = 0.0;
  for (var i = 0; i < a.length; i++) {
    ab += (a[i] - ma) * (b[i] - mb);
    aa += (a[i] - ma) * (a[i] - ma);
  }
  final k = aa == 0 ? 1.0 : ab / aa;
  var ergste = 0.0;
  for (var v = 0; v < _fijn; v += _vak) {
    for (var u = 0; u < _fijn; u += _vak) {
      var s = 0.0;
      for (var y = v; y < v + _vak; y++) {
        for (var x = u; x < u + _vak; x++) {
          final i = y * _fijn + x;
          s += ((a[i] - ma) * k + mb - b[i]).abs();
        }
      }
      ergste = math.max(ergste, s / (_vak * _vak));
    }
  }
  return ergste;
}

double _verband(List<double> a, List<double> b) {
  final ma = a.reduce((x, y) => x + y) / a.length, mb = b.reduce((x, y) => x + y) / b.length;
  var s = 0.0, sa = 0.0, sb = 0.0;
  for (var i = 0; i < a.length; i++) {
    final x = a[i] - ma, y = b[i] - mb;
    s += x * y;
    sa += x * x;
    sb += y * y;
  }
  return sa == 0 || sb == 0 ? 0 : s / math.sqrt(sa * sb);
}

/// Eén keer uitgerekend per hoes, en gedeeld met de catalogus.
String hoesMerkVan(Uint8List b) => CoverEnricher.hoesMerk(b);

/// Loopt op de pc je hele bibliotheek af, de kleinste hoes eerst.
class HoesScherper {
  HoesScherper({
    required this.albums,
    required this.zoek,
    required this.haal,
    required this.neem,
    required this.zet,
    required this.map,
    this.gelijk = _hier,
    bool Function()? mag,
    this.adem = const Duration(seconds: 7),
    DateTime Function()? klok,
    this.log,
  })  : mag = mag ?? (() => true),
        klok = klok ?? DateTime.now;

  final List<Album> Function() albums;

  /// Null: geen antwoord.
  final Future<List<AppleAlbum>?> Function(String vraag) zoek;
  final Future<Uint8List?> Function(String url) haal;
  final Future<void> Function(Album a, Uint8List hoes, String bron) neem;

  /// Zoals jij een hoes kiest.
  final Future<void> Function(Album a, Uint8List hoes) zet;
  final Future<HoesGelijkenis?> Function(Uint8List a, Uint8List b) gelijk;
  final String Function() map;
  final bool Function() mag;

  /// Apple wil hoogstens twintig vragen per minuut, en de radio vraagt daar ook.
  final Duration adem;
  final DateTime Function() klok;
  final void Function(String)? log;

  static Future<HoesGelijkenis?> _hier(Uint8List a, Uint8List b) async => hoesGelijkenis(a, b);

  /// Per album: het merk van de hoes die nagekeken is, wanneer, en dat van de kleinere die ze verving.
  final _gezien = <String, (String, int, String?)>{};

  /// Van elke scherpere hoes dezelfde hoes daarvoor: haar merk en haar maat. Wie al een van die in een muziekbestand heeft staan,
  /// hoeft dat bestand niet opnieuw te schrijven (hoes_in_bestand.dart).
  static final _eerder = <String, (String, int)>{};
  static void onthoud(String nieuw, String oud, int maat) => _eerder[nieuw] = (oud, maat);

  static Map<String, int> _keten(String merk) {
    final uit = <String, int>{};
    for (var e = _eerder[merk]; e != null && !uit.containsKey(e.$1); e = _eerder[e.$1]) {
      uit[e.$1] = e.$2;
    }
    return uit;
  }

  static Set<String> eerderVan(String merk) => _keten(merk).keys.toSet();

  /// Hoe groot [oud] was, als [merk] daar de scherpere versie van is. Null: een ander beeld.
  static int? maatVan(String merk, String oud) => _keten(merk)[oud];

  static void vergeetVoorToets() => _eerder.clear();

  /// Waar jij nog tussen kiest, per album. En de grotere die je niet wilde: merk van je eigen hoes, en het adres.
  final _keuzes = <String, HoesKeuze>{};
  final _nee = <String>{};
  static String _neeSleutel(HoesKeuze k) => '${k.merk}|${k.url}';

  /// Wat je deze sessie koos, om het terug te draaien.
  final _gekozen = <String, HoesKeuze>{};

  /// Er is een vraag bij of af.
  void Function()? bijKeuze;

  /// Hoger zodra een ronde anders kijkt: wat een oudere zonder uitkomst liet, wordt dan opnieuw bekeken.
  static const _regel = 2;

  bool _bezig = false;
  File get _bestand => File('${map()}${Platform.pathSeparator}hoes_scherper.json');

  Future<void>? _leest;
  Future<void> lees() => _leest ??= _doeLees();

  Future<void> _doeLees() async {
    try {
      final j = jsonDecode(await _bestand.readAsString()) as Map<String, dynamic>;
      for (final e in (j['gezien'] as Map<String, dynamic>).entries) {
        final v = e.value as List;
        if (j['regel'] != _regel && v.length < 3) continue;
        _gezien[e.key] = (v[0] as String, v[1] as int, v.length > 2 ? v[2] as String : null);
      }
      for (final e in (j['eerder'] as Map<String, dynamic>).entries) {
        final v = e.value as List;
        onthoud(e.key, v[0] as String, v[1] as int);
      }
      for (final k in (j['keuze'] as List? ?? const []).map(HoesKeuze.uit).nonNulls) {
        _keuzes[k.sleutel] = k;
      }
      _nee.addAll((j['nee'] as List? ?? const []).cast<String>());
    } catch (_) {/* dan kijkt hij alles nog eens na */}
  }

  /// Eén tegelijk: een ronde en een keuze van jou schrijven allebei.
  Future<void> _schrijft = Future.value();
  Future<void> _bewaar() => _schrijft = _schrijft.then((_) => _schrijf());

  Future<void> _schrijf() async {
    try {
      final tmp = File('${_bestand.path}.nieuw');
      await tmp.writeAsString(jsonEncode({
        'regel': _regel,
        'gezien': {for (final e in _gezien.entries) e.key: [e.value.$1, e.value.$2, ?e.value.$3]},
        'eerder': {for (final e in _eerder.entries) e.key: [e.value.$1, e.value.$2]},
        'keuze': [for (final k in _keuzes.values) k.toJson()],
        'nee': [..._nee],
      }));
      await tmp.rename(_bestand.path);
    } catch (e) {
      log?.call('hoes_scherper.json niet bewaard: $e');
    }
  }

  static String sleutelVan(Album a) => '${normKey(a.artist)}|${normKey(a.title)}${a.plaat == null ? '' : '|${a.plaat}'}';
  static int _maat(Uint8List b) => switch (imageSize(b)) { final m? => math.min(m.w, m.h), null => 0 };

  Future<({int beter, int gezien, int over})> ronde() async {
    if (_bezig) return (beter: 0, gezien: 0, over: 0);
    _bezig = true;
    var beter = 0, gezien = 0, over = 0, storing = 0;
    try {
      await lees();
      final werk = <({Album a, int maat})>[];
      // Elk merk kost een halve milliseconde, en het zijn er 1700: tussendoor mag het scherm tekenen.
      final beurt = Stopwatch()..start();
      for (final a in [...albums()]) {
        if (beurt.elapsedMilliseconds >= 6) {
          await Future<void>.delayed(Duration.zero);
          beurt.reset();
        }
        final h = a.cover;
        if (h == null) continue;
        final m = _maat(h);
        if (m < 32 || m >= kHoesKlaar) continue;
        final al = _gezien[sleutelVan(a)];
        if (al != null) {
          final merk = hoesMerkVan(h);
          // Je zette de oude terug.
          if (merk == al.$3) continue;
          if (merk == al.$1 && klok().millisecondsSinceEpoch - al.$2 < _opnieuwNa.inMilliseconds) continue;
        }
        werk.add((a: a, maat: m));
      }
      final volgorde = {for (final (i, w) in werk.indexed) w.a: i};
      werk.sort((x, y) => x.maat != y.maat ? x.maat - y.maat : volgorde[x.a]! - volgorde[y.a]!);
      for (final (i, w) in werk.indexed) {
        if (!mag() || storing >= _storingenOpRij) {
          over += werk.length - i;
          break;
        }
        final r = await _een(w.a, w.maat);
        if (r == null) {
          storing++;
          over++;
        } else {
          storing = 0;
          gezien++;
          if (r) beter++;
          if (r || gezien % 20 == 0) await _bewaar();
        }
        if (adem > Duration.zero) await Future<void>.delayed(adem);
      }
      if (gezien > 0) await _bewaar();
    } finally {
      _bezig = false;
    }
    if (gezien + over > 0) log?.call('ronde: $gezien nagekeken, $beter scherper, $over voor de volgende keer');
    return (beter: beter, gezien: gezien, over: over);
  }

  /// Scherper geworden? Null: geen antwoord, dus later opnieuw.
  Future<bool?> _een(Album a, int maat) async {
    final h = a.cover!, sleutel = sleutelVan(a), merk = hoesMerkVan(h);
    final l = await zoek('${a.artist} ${a.title.replaceAll(_haakjes, '')}'.trim());
    if (l == null) return null;
    ({AppleAlbum album, double tekening})? beste, bijna;
    for (final k in appleKandidaten(l, a.artist, a.title)) {
      final klein = await haal(appleHoes(k.hoes, 300));
      if (klein == null) continue;
      final g = await gelijk(h, klein);
      if (zelfdeBeeld(g)) {
        if (g!.tekening > (beste?.tekening ?? 0)) beste = (album: k, tekening: g.tekening);
      } else if (lijktErop(g) && g!.tekening > (bijna?.tekening ?? 0) && !_nee.contains('$merk|${k.hoes}')) {
        bijna = (album: k, tekening: g.tekening);
      }
    }
    var groot = h;
    if (beste != null) {
      final b = await haal(appleHoes(beste.album.hoes, kHoesTot));
      if (b == null) return null;
      if (_maat(b) >= maat * _scheelt) groot = b;
    }
    if (identical(groot, h)) {
      if (!await _legVoor(a, sleutel, merk, maat, bijna?.album)) return null;
    } else {
      _keuzes.remove(sleutel);
    }
    // Intussen kan er een andere gekozen zijn.
    final gekozen = identical(groot, h) || !identical(a.cover, h);
    _gezien[sleutel] = (gekozen ? merk : hoesMerkVan(groot), klok().millisecondsSinceEpoch, gekozen ? null : merk);
    if (gekozen) return false;
    await _bewaarOud(sleutel, merk, h);
    onthoud(hoesMerkVan(groot), merk, maat);
    await neem(a, groot, 'ap:${beste!.album.id}');
    log?.call('${a.artist} – ${a.title}: $maat → ${_maat(groot)} punten (ap:${beste.album.id}, ${beste.tekening.toStringAsFixed(3)})');
    return true;
  }

  /// Legt [bij] voor als ze echt groter is. False: geen antwoord, dus later opnieuw.
  Future<bool> _legVoor(Album a, String sleutel, String merk, int maat, AppleAlbum? bij) async {
    final had = _keuzes.remove(sleutel);
    if (bij != null) {
      final b = await haal(appleHoes(bij.hoes, kHoesTot));
      if (b == null) return false;
      final groot = _maat(b);
      if (groot >= maat * _scheelt) {
        _keuzes[sleutel] =
            HoesKeuze(sleutel: sleutel, artiest: a.artist, titel: a.title, merk: merk, maat: maat, url: bij.hoes, groot: groot);
      }
    }
    if (had?.url != _keuzes[sleutel]?.url) bijKeuze?.call();
    return true;
  }

  /// Waar jij tussen kiest, de kleinste hoes eerst. Koos je intussen al een andere, dan vervalt de vraag.
  List<HoesKeuze> keuzes() {
    if (_keuzes.isEmpty) return const [];
    final titels = {for (final k in _keuzes.values) k.titel};
    final op = {for (final a in albums()) if (titels.contains(a.title)) sleutelVan(a): a};
    return [for (final k in _keuzes.values) if (_geldt(k, op[k.sleutel])) k]
      ..sort((x, y) => x.maat != y.maat ? x.maat - y.maat : x.sleutel.compareTo(y.sleutel));
  }

  bool _geldt(HoesKeuze k, Album? a) => switch (a?.cover) { final h? => hoesMerkVan(h) == k.merk, null => false };

  /// Wat het keuzescherm vraagt, hier of op een ander toestel: `op` is `lijst`, `groter`, `houd` of `terug`, `k` het album.
  Future<Map<String, dynamic>> antwoord(Map<String, dynamic> q) async {
    await lees();
    final k = '${q['k'] ?? ''}';
    final ok = switch (q['op']) {
      'groter' => await _neemGroter(k),
      'houd' => _houdEigen(k),
      'terug' => await _draaiTerug(k),
      _ => true,
    };
    if (ok && k.isNotEmpty) {
      await _bewaar();
      bijKeuze?.call();
    }
    return {'ok': ok, 'lijst': [for (final x in keuzes()) x.toJson()]};
  }

  HoesKeuze? _geldig(String sleutel) => switch (_keuzes[sleutel]) { final k? when _geldt(k, _album(k)) => k, _ => null };
  Album? _album(HoesKeuze k) => albums().where((a) => a.title == k.titel && sleutelVan(a) == k.sleutel).firstOrNull;

  Future<bool> _neemGroter(String sleutel) async {
    final k = _geldig(sleutel);
    if (k == null) return false;
    final b = await haal(appleHoes(k.url, kHoesTot));
    // Ophalen duurt even: intussen kan de bibliotheek opnieuw gebouwd zijn.
    final a = _geldig(sleutel) == null ? null : _album(k);
    if (b == null || a == null) return false;
    await _bewaarOud(sleutel, k.merk, a.cover!);
    await zet(a, b);
    _keuzes.remove(sleutel);
    _gekozen[sleutel] = k;
    _gezien[sleutel] = (hoesMerkVan(b), klok().millisecondsSinceEpoch, k.merk);
    log?.call('${k.artiest} – ${k.titel}: jij koos de grotere, ${k.maat} → ${_maat(b)} punten');
    return true;
  }

  bool _houdEigen(String sleutel) {
    final k = _geldig(sleutel);
    if (k == null) return false;
    _nee.add(_neeSleutel(k));
    _gekozen[sleutel] = _keuzes.remove(sleutel)!;
    log?.call('${k.artiest} – ${k.titel}: jij hield je eigen hoes');
    return true;
  }

  Future<bool> _draaiTerug(String sleutel) async {
    final k = _gekozen[sleutel], a = k == null ? null : _album(k);
    if (k == null || a == null) return false;
    if (!_nee.remove(_neeSleutel(k))) {
      try {
        await zet(a, await _oudeHoes(k.merk).readAsBytes());
      } on FileSystemException catch (e) {
        log?.call('$sleutel: oude hoes niet terug: $e');
        return false;
      }
    }
    _keuzes[sleutel] = _gekozen.remove(sleutel)!;
    return true;
  }

  File _oudeHoes(String merk) => File([map(), 'hoes_kleiner', '$merk.jpg'].join(Platform.pathSeparator));

  Future<void> _bewaarOud(String sleutel, String merk, Uint8List b) async {
    try {
      await (await _oudeHoes(merk).create(recursive: true)).writeAsBytes(b);
    } catch (e) {
      log?.call('$sleutel: oude hoes niet bewaard: $e');
    }
  }
}
