/// Het geluid en de trilling van papier dat omgaat.
///
/// Het geluid is zelf gemaakt, uit ruis: geen opname. Het gaat buiten de speler om, zodat de muziek gewoon doorspeelt.
library;

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _tempo = 44100;

/// In dB onder het luidste wat kan.
const _sterkte = -45.0;

/// Zoveel verschillende geluiden: drie voor één blad, het laatste voor een stapeltje.
const kRitsels = 4;

/// Een vlakke zeef: alles boven [toon] zakt langzaam weg. Een smalle zou borrelen, en dan klinkt papier zwaar.
class _Zeef {
  double _y = 0;
  double door(double x, double toon) => _y += (1 - math.exp(-2 * math.pi * toon / _tempo)) * (x - _y);
}

/// Rond op van [van] tot [top], en rond af tot [tot]: nergens een knik.
double _heuvel(double t, double van, double top, double tot) {
  if (t <= van || t >= tot) return 0;
  final s = math.sin(math.pi / 2 * (t < top ? (t - van) / (top - van) : (tot - t) / (tot - top)));
  return s * s;
}

/// Een wav van papier. [nr] onder drie: één blad dat omslaat. Drie: meer bladen na elkaar.
///
/// Een blaadje van een cd-boekje weegt bijna niets: één kort, dun veegje, zonder laag en zonder plof als het neerkomt. Saber
/// koos dit op 31-12-2026 uit vijf ("flinter, maar iets langer"), na "zoals een krant" en "te zwaar, het is geen boek".
Uint8List maakRitsel(int nr) {
  final stapel = nr == kRitsels - 1, rek = stapel ? 1.0 : 1 + .07 * (nr - 1);
  final n = ((_blad * rek + (stapel ? .20 : .02)) * _tempo).round(), uit = Float64List(n);
  for (var b = 0; b < (stapel ? 4 : 1); b++) {
    _veeg(uit, math.Random(701 + nr * 19 + b * 29), begin: b * .055, rek: rek);
  }
  // Even sterk voor elk geluid. Je hoort het naast je muziek, niet erboven.
  final maat = math.pow(10, _sterkte / 20) / math.sqrt(uit.fold(0.0, (a, x) => a + x * x) / n);
  final wav = ByteData(44 + n * 2);
  void tekst(int plek, String s) {
    for (var i = 0; i < 4; i++) {
      wav.setUint8(plek + i, s.codeUnitAt(i));
    }
  }

  tekst(0, 'RIFF');
  wav.setUint32(4, 36 + n * 2, Endian.little);
  tekst(8, 'WAVE');
  tekst(12, 'fmt ');
  wav
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _tempo, Endian.little)
    ..setUint32(28, _tempo * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tekst(36, 'data');
  wav.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    wav.setInt16(44 + i * 2, (uit[i] * maat * 32767).round(), Endian.little);
  }
  return wav.buffer.asUint8List();
}

/// Zo lang duurt één blad, in seconden.
const _blad = .35;

/// Eén blad, bij wat er al in [uit] staat.
void _veeg(Float64List uit, math.Random r, {required double begin, required double rek}) {
  final hoog = [_Zeef(), _Zeef()], laag = [_Zeef(), _Zeef(), _Zeef()];
  for (var i = (begin * _tempo).round(); i < uit.length; i++) {
    final t = (i / _tempo - begin) / rek;
    // De toon gaat even mee omhoog: fwip.
    final toon = 6500 * (.5 + .5 * _heuvel(t, -.02, .14, _blad + .05));
    var x = r.nextDouble() * 2 - 1;
    for (final z in hoog) {
      x = z.door(x, toon);
    }
    for (final (z, bas) in [(laag[0], 1700.0), (laag[1], 1700.0), (laag[2], 1200.0)]) {
      x -= z.door(x, bas);
    }
    uit[i] += x * _heuvel(t, 0, .12, _blad);
  }
}

/// Speelt het papier. Mislukt het, dan blijft het stil: bladeren gaat altijd door.
class Ritsel {
  Ritsel({required this.map, required this.aan, this.tv = false, void Function(String pad)? speler, Future<void> Function()? tril})
    : _speler = speler ?? _speel,
      _tril = tril ?? HapticFeedback.selectionClick;

  final Directory Function() map;

  /// De schakelaar in Instellingen.
  final bool Function() aan;

  /// Op een tv geen geluid door de muziek heen, en er is niets dat trilt.
  final bool tv;
  final void Function(String pad) _speler;
  final Future<void> Function() _tril;

  static const _kanaal = MethodChannel('debridmusic/ritsel');
  static const _uitgave = 3;
  List<String>? _paden;
  Future<void>? _bezig;
  int _beurt = 0;

  /// Zet de geluiden klaar, één keer.
  Future<void> klaar() => _bezig ??= _maak();

  Future<void> _maak() async {
    if (tv || !aan()) {
      _bezig = null;
      return;
    }
    try {
      final d = Directory('${map().path}${Platform.pathSeparator}geluid');
      await d.create(recursive: true);
      final paden = [for (var i = 0; i < kRitsels; i++) '${d.path}${Platform.pathSeparator}papier$_uitgave-$i.wav'];
      for (final (i, p) in paden.indexed) {
        if (!await File(p).exists()) await File(p).writeAsBytes(await Isolate.run(() => maakRitsel(i)));
      }
      await for (final f in d.list()) {
        if (f is File && !paden.contains(f.path)) await f.delete();
      }
      _paden = paden;
      if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) await _kanaal.invokeMethod<void>('laad', paden);
    } catch (e) {
      debugPrint('papiergeluid: $e');
    }
  }

  /// [kracht] 1: één blad. Minder: er gaan er meer tegelijk om.
  void blad(double kracht) {
    if (tv || !aan()) return;
    unawaited(_tril().catchError((Object _) {}));
    final p = _paden;
    if (p == null) {
      unawaited(klaar());
      return;
    }
    try {
      _speler(kracht < .99 ? p.last : p[_beurt++ % (kRitsels - 1)]);
    } catch (e) {
      debugPrint('papiergeluid: $e');
    }
  }

  static void _speel(String pad) {
    if (Platform.isWindows) return _WinGeluid.speel(pad);
    unawaited(_kanaal.invokeMethod<void>('speel', pad).catchError((Object _) {}));
  }
}

/// Windows speelt een wav zelf, naast wat er al klinkt.
abstract final class _WinGeluid {
  static final _plaats = ffi.DynamicLibrary.open('kernel32.dll')
      .lookupFunction<ffi.Pointer<ffi.Uint16> Function(ffi.Uint32, ffi.Size), ffi.Pointer<ffi.Uint16> Function(int, int)>('LocalAlloc');
  static final _play = ffi.DynamicLibrary.open('winmm.dll')
      .lookupFunction<
        ffi.Int32 Function(ffi.Pointer<ffi.Uint16>, ffi.Pointer<ffi.Void>, ffi.Uint32),
        int Function(ffi.Pointer<ffi.Uint16>, ffi.Pointer<ffi.Void>, int)
      >('PlaySoundW');

  /// Vier paden in totaal, en die blijven staan.
  static final _namen = <String, ffi.Pointer<ffi.Uint16>>{};

  static void speel(String pad) {
    final naam = _namen.putIfAbsent(pad, () {
      final p = _plaats(0x40, (pad.length + 1) * 2);
      p.asTypedList(pad.length + 1).setAll(0, [...pad.codeUnits, 0]);
      return p;
    });
    // Uit een bestand, zonder te wachten, en zonder pieptoon als het bestand weg is.
    _play(naam, ffi.nullptr, 0x20000 | 0x1 | 0x2);
  }
}
