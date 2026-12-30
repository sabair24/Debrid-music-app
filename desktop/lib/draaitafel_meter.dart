/// De draaitafelproef (draaitafel.dart) op bestanden: lezen met ffmpeg, rekenen op een eigen draad, en de uitslag
/// onthouden in `draaitafel.json`.
///
/// De sleutel is het geluid zelf (de MD5 uit de STREAMINFO, of zonder MD5 een stuk van het geluid: [geluidsSleutel]): een
/// kopie die verhuist, een andere albumnaam krijgt of naar `_dubbel` gaat, blijft dezelfde kopie.
///
/// Wie meet: elke binnenkomer (`merkVinylspoor`), en wat je zelf laat nakijken (`keurVersie`, versie_acties.dart). De
/// opruiming bij de start meet niets: zij kijkt alleen wat al bekend is ([bekendeDraai]). Saber, 26-12-2026, over de
/// kopieën die er al waren: *"ja doe maar"* op "Je krijgt eerst de lijst te zien voor er iets weggaat".
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import 'draaitafel.dart';
import 'echtheid_meter.dart' show leesStreaminfo;
import 'ffmpeg.dart';

/// Wie de proef doet op een kandidaat naast je cd ([Draaimeter.meet]); null tot de pc hem zet (main.dart) — dan geen
/// proef, zoals in een toets of op een toestel.
Future<Draai?> Function(String digitaal, String kandidaat)? draaiVan;

/// Wat de proef al zei over een pad, zonder te meten ([Draaimeter.bekend]).
Draai? Function(String pad)? bekendeDraai;

/// [pad] als mono op [kDraaiHz]. Null als ffmpeg het niet kan.
Future<Float32List?> leesVoorDraai(String ffmpeg, String pad) async {
  final p = await Process.start(ffmpeg, [
    '-nostdin', '-hide_banner', '-loglevel', 'error', '-i', pad, //
    '-map', '0:a:0', '-ac', '1', '-ar', '$kDraaiHz', '-f', 'f32le', 'pipe:1',
  ]);
  unawaited(p.stderr.drain<void>());
  final bytes = BytesBuilder(copy: false);
  try {
    await for (final stuk in p.stdout.timeout(const Duration(minutes: 2))) {
      bytes.add(stuk);
    }
    if (await p.exitCode.timeout(const Duration(seconds: 10)) != 0) return null;
  } on TimeoutException {
    p.kill();
    return null;
  }
  final b = bytes.takeBytes();
  return Float32List.sublistView(b, 0, b.length & ~3);
}

/// De proef op twee bestanden, helemaal op een eigen draad: lezen én rekenen. Op het hoogste niveau: een closure in een
/// klasse neemt `this` mee, en dat kan niet over naar die draad.
Future<Draai?> meetDraaiVanBestanden(String ffmpeg, String digitaal, String kandidaat) => Isolate.run(() async {
      final a = await leesVoorDraai(ffmpeg, digitaal);
      final b = a == null ? null : await leesVoorDraai(ffmpeg, kandidaat);
      return b == null ? null : meetDraai(a!, b);
    }, debugName: 'draaitafelproef');

/// Een kenmerk voor het geluid in de FLAC [pad], voor een bestand zonder MD5 in zijn kop: hoe lang het geluid is, en 64 KB
/// aan het begin en in het midden ervan. De tags tellen niet mee. Null als er geen geluid in zit.
///
/// Eén op de zes "studio's" en één op de dertig vinyls heeft geen MD5. Zonder kenmerk was er geen proef, en dan gold de
/// oude regel weer: zo'n nep-vinyl kwam binnen (Kalemba en I Don't Need a Man, 26-12-2026).
String? geluidsSleutel(String pad) {
  RandomAccessFile? f;
  try {
    f = File(pad).openSync();
    final lengte = f.lengthSync();
    final kop = f.readSync(1 << 20);
    var p = 0;
    while (p + 4 <= kop.length && !(kop[p] == 0x66 && kop[p + 1] == 0x4C && kop[p + 2] == 0x61 && kop[p + 3] == 0x43)) {
      p++;
    }
    p += 4;
    // Voorbij de blokken met tags en hoezen.
    for (var laatste = false; !laatste;) {
      f.setPositionSync(p);
      final b = f.readSync(4);
      if (b.length < 4) return null;
      laatste = b[0] & 0x80 != 0;
      p += 4 + ((b[1] << 16) | (b[2] << 8) | b[3]);
    }
    final geluid = lengte - p;
    if (geluid <= 0) return null;
    final uit = BytesBuilder()..add(utf8.encode('$geluid|'));
    for (final van in [p, p + geluid ~/ 2]) {
      f.setPositionSync(van);
      uit.add(f.readSync(1 << 16));
    }
    return 'g${sha256.convert(uit.takeBytes())}';
  } catch (_) {
    return null;
  } finally {
    f?.closeSync();
  }
}

/// Hetzelfde voor een bestand dat geen FLAC is (.wv, .aiff): zijn lengte, en 64 KB aan het begin en in het midden. Hier
/// tellen de tags wel mee: na een andere tag wordt er één keer opnieuw gemeten.
///
/// Zonder kenmerk was er geen proef: "B1.Joe Le Taxi.wv" kwam van een plaat, en ging er niet als vinyl bij (29-12-2026).
String? bestandsSleutel(String pad) {
  RandomAccessFile? f;
  try {
    f = File(pad).openSync();
    final lengte = f.lengthSync();
    if (lengte <= 0) return null;
    final uit = BytesBuilder()..add(utf8.encode('$lengte|'));
    for (final van in [0, lengte ~/ 2]) {
      f.setPositionSync(van);
      uit.add(f.readSync(1 << 16));
    }
    return 'b${sha256.convert(uit.takeBytes())}';
  } catch (_) {
    return null;
  } finally {
    f?.closeSync();
  }
}

class Draaimeter {
  /// [meting]: de proef zelf; alleen een toets geeft een andere.
  Draaimeter({this.bestand, Future<Draai?> Function(String digitaal, String kandidaat)? meting}) : _meting = meting;

  final String? bestand;
  final Future<Draai?> Function(String digitaal, String kandidaat)? _meting;
  final Map<String, Draai> _geheugen = {};
  bool _geladen = false;
  Timer? _bewaren;

  /// Eén tegelijk: twee nummers van 24/192 naast elkaar kosten samen een halve gigabyte.
  Future<void> _rij = Future.value();

  static String? _sleutel(String pad) {
    final md5 = leesStreaminfo(pad)?.md5;
    if (md5 == null) return pad.toLowerCase().endsWith('.flac') ? null : bestandsSleutel(pad);
    return RegExp(r'^0*$').hasMatch(md5) ? geluidsSleutel(pad) : md5;
  }

  /// Inlezen, zodat [bekend] meteen antwoordt.
  Future<void> laad() async {
    if (_geladen) return;
    _geladen = true;
    final b = bestand;
    if (b == null) return;
    try {
      final j = jsonDecode(await File(b).readAsString());
      if (j is! Map) return;
      for (final e in j.entries) {
        final w = e.value;
        if (w is! Map) continue;
        final soort = Draaisoort.values.asNameMap()[w['s']];
        if (soort == null) continue;
        double g(String k) => (w[k] as num?)?.toDouble() ?? 0;
        _geheugen['${e.key}'] = (
          soort: soort,
          toeren: (w['t'] as num?)?.toInt() ?? 0,
          golfUs: g('g'),
          maal: g('m'),
          trilUs: g('r'),
          ppm: g('p'),
          seconden: g('d'),
        );
      }
    } catch (_) {/* geen of een kapot bestand: opnieuw meten */}
  }

  Future<void> bewaar() async {
    final b = bestand;
    if (b == null) return;
    try {
      final tmp = File('$b.tmp');
      await tmp.writeAsString(jsonEncode({
        for (final MapEntry(key: k, value: d) in _geheugen.entries)
          k: {
            's': d.soort.name,
            't': d.toeren,
            'g': d.golfUs,
            'm': d.maal,
            'r': d.trilUs,
            'p': d.ppm,
            'd': d.seconden,
          },
      }));
      await tmp.rename(b);
    } catch (_) {/* volgende keer */}
  }

  /// Wat al gemeten is over het geluid in [pad]; null als dat nog niet gebeurde.
  Draai? bekend(String pad) {
    if (_geheugen.isEmpty) return null;
    final k = _sleutel(pad);
    return k == null ? null : _geheugen[k];
  }

  /// De proef op [kandidaat] naast [digitaal]. Null als het niet te meten is; dat wordt niet onthouden.
  Future<Draai?> meet(String digitaal, String kandidaat) async {
    await laad();
    final k = _sleutel(kandidaat);
    if (k == null) return null;
    final al = _geheugen[k];
    if (al != null) return al;
    final beurt = _rij.then((_) async {
      if (_geheugen[k] case final d?) return d;
      try {
        if (_meting case final m?) return await m(digitaal, kandidaat);
        final exe = Ffmpeg().pad;
        return exe == null ? null : await meetDraaiVanBestanden(exe, digitaal, kandidaat);
      } catch (_) {
        return null;
      }
    });
    _rij = beurt;
    final d = await beurt;
    if (d == null) return null;
    _geheugen[k] = d;
    if (bestand != null) {
      _bewaren?.cancel();
      _bewaren = Timer(const Duration(seconds: 5), () => unawaited(bewaar()));
    }
    return d;
  }
}
