/// De hoes die je al hebt, zo scherp als hij bestaat.
///
/// Saber, 02-01-2027, toen MAYHEM van 700 naar 3000 punten ging: *"wow wat een verschil, het is waarschijnlijk nog bij heel veel
/// andere albums zo, ik wil altijd de beste !!! de app moet dat automatisch doen"*. Gemeten die dag op 1740 albums: 433 hoezen
/// onder de 700 punten, en maar 33 boven de 1400. Deezer geeft nooit meer dan 1200; bij Apple staat vaak dezelfde hoes op 1400
/// tot 3000.
///
/// **Alleen hetzelfde beeld.** Een hoes wordt vervangen door precies dezelfde, groter. Zo kan er nooit een verkeerde hoes
/// komen, en blijft wat je zelf koos jouw keuze.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'beeldmaat.dart';
import 'cachesleutel.dart' show fnv1aBytes, fnv1aVan;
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

/// Hetzelfde merk als `CoverEnricher.hoesMerk`.
String hoesMerkVan(Uint8List b) => fnv1aBytes(b, fnv1aVan(b.length.toString())).toRadixString(16);

/// Loopt op de pc je hele bibliotheek af, de kleinste hoes eerst.
class HoesScherper {
  HoesScherper({
    required this.albums,
    required this.zoek,
    required this.haal,
    required this.neem,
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

  bool _gelezen = false, _bezig = false;
  File get _bestand => File('${map()}${Platform.pathSeparator}hoes_scherper.json');

  Future<void> lees() async {
    if (_gelezen) return;
    _gelezen = true;
    try {
      final j = jsonDecode(await _bestand.readAsString()) as Map<String, dynamic>;
      for (final e in (j['gezien'] as Map<String, dynamic>).entries) {
        final v = e.value as List;
        _gezien[e.key] = (v[0] as String, v[1] as int, v.length > 2 ? v[2] as String : null);
      }
      for (final e in (j['eerder'] as Map<String, dynamic>).entries) {
        final v = e.value as List;
        onthoud(e.key, v[0] as String, v[1] as int);
      }
    } catch (_) {/* dan kijkt hij alles nog eens na */}
  }

  Future<void> _bewaar() async {
    try {
      final tmp = File('${_bestand.path}.nieuw');
      await tmp.writeAsString(jsonEncode({
        'gezien': {for (final e in _gezien.entries) e.key: [e.value.$1, e.value.$2, ?e.value.$3]},
        'eerder': {for (final e in _eerder.entries) e.key: [e.value.$1, e.value.$2]},
      }));
      await tmp.rename(_bestand.path);
    } catch (e) {
      log?.call('hoes_scherper.json niet bewaard: $e');
    }
  }

  static String _sleutel(Album a) => '${normKey(a.artist)}|${normKey(a.title)}${a.plaat == null ? '' : '|${a.plaat}'}';
  static int _maat(Uint8List b) => switch (imageSize(b)) { final m? => math.min(m.w, m.h), null => 0 };

  Future<({int beter, int gezien, int over})> ronde() async {
    if (_bezig) return (beter: 0, gezien: 0, over: 0);
    _bezig = true;
    var beter = 0, gezien = 0, over = 0, storing = 0;
    try {
      await lees();
      final werk = <({Album a, int maat})>[];
      for (final a in albums()) {
        final h = a.cover;
        if (h == null) continue;
        final m = _maat(h);
        if (m < 32 || m >= kHoesKlaar) continue;
        final al = _gezien[_sleutel(a)];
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
    final h = a.cover!, sleutel = _sleutel(a), merk = hoesMerkVan(h);
    final l = await zoek('${a.artist} ${a.title.replaceAll(_haakjes, '')}'.trim());
    if (l == null) return null;
    ({AppleAlbum album, double tekening})? beste;
    for (final k in appleKandidaten(l, a.artist, a.title)) {
      final klein = await haal(appleHoes(k.hoes, 300));
      if (klein == null) continue;
      final g = await gelijk(h, klein);
      if (zelfdeBeeld(g) && g!.tekening > (beste?.tekening ?? 0)) beste = (album: k, tekening: g.tekening);
    }
    var groot = h;
    if (beste != null) {
      final b = await haal(appleHoes(beste.album.hoes, kHoesTot));
      if (b == null) return null;
      if (_maat(b) >= maat * _scheelt) groot = b;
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

  Future<void> _bewaarOud(String sleutel, String merk, Uint8List b) async {
    try {
      final d = await Directory('${map()}${Platform.pathSeparator}hoes_kleiner').create(recursive: true);
      await File('${d.path}${Platform.pathSeparator}$merk.jpg').writeAsBytes(b);
    } catch (e) {
      log?.call('$sleutel: oude hoes niet bewaard: $e');
    }
  }
}
