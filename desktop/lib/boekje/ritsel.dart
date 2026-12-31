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

const _tempo = 22050;

/// In dB onder het luidste wat kan.
const _sterkte = -40.0;

/// Zoveel verschillende geluiden: drie voor één blad, het laatste voor een stapeltje.
const kRitsels = 4;

/// Laat van ruis alleen een streek door, en die mag onderweg verschuiven.
class _Zeef {
  double laag = 0, band = 0;

  void door(double x, double toon, double demp) {
    final g = 2 * math.sin(math.pi * math.min(toon, _tempo / 6) / _tempo);
    band += g * (x - laag - demp * band);
    laag += g * band;
  }
}

/// Zacht op van [van] tot [top], en zacht af tot [tot].
double _heuvel(double t, double van, double top, double tot) => t <= van || t >= tot
    ? 0
    : .5 - .5 * math.cos(math.pi * (t < top ? (t - van) / (top - van) : (tot - t) / (tot - top)));

/// Een wav van papier. [nr] onder drie: één blad dat omslaat. Drie: meer bladen na elkaar.
///
/// Het papier van een cd-boekje is glad en stevig. Het knispert niet, zoals een krant: het zucht door de lucht, schuift even
/// over het blad eronder, en komt met een plofje neer (Saber, 31-12-2026: "te hard, subtiel maar hoorbaar").
Uint8List maakRitsel(int nr) {
  final stapel = nr == kRitsels - 1, bladen = stapel ? 4 : 1;
  final n = ((.50 + (stapel ? .24 : nr * .025)) * _tempo).round(), uit = Float64List(n);
  for (var b = 0; b < bladen; b++) {
    _blad(uit, math.Random(101 + nr * 13 + b * 29), begin: b * .075, val: stapel ? .4 : 1);
  }
  // Rustig in, en op nul uit: anders tikt de luidspreker.
  for (var i = 0; i < n; i++) {
    uit[i] *= math.min(1.0, math.min(i / 400, (n - 1 - i) / 1500));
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

/// Eén blad, bij wat er al in [uit] staat.
void _blad(Float64List uit, math.Random r, {required double begin, double val = 1}) {
  final lucht = _Zeef(), glij = _Zeef(), plof = _Zeef(), buig = _Zeef(), dak = _Zeef(), dak2 = _Zeef();
  final neer = .40 + r.nextDouble() * .03;
  // Twee zachte buigjes, geen kreukjes: ze komen op in vijf tot tien milliseconden.
  final buigjes = [
    for (var i = 0; i < 2; i++)
      (op: .08 + .13 * (i + r.nextDouble()), hard: .10 + .10 * r.nextDouble(), lang: .005 + .006 * r.nextDouble()),
  ];
  var golf = 0.0, golfje = 0.0;
  for (var i = (begin * _tempo).round(); i < uit.length; i++) {
    final t = i / _tempo - begin, ruis = r.nextDouble() * 2 - 1;
    // De lucht staat nooit helemaal stil, en dan klinkt het niet als een sissende kraan.
    golf += .003 * (r.nextDouble() * 2 - 1 - golf);
    golfje += .01 * (golf - golfje);
    lucht.door(ruis, 1200 * (.65 + .75 * _heuvel(t, .01, .19, .46)), 1.1);
    glij.door(ruis, 2400, 1.2);
    plof.door(ruis, 330, 1);
    buig.door(ruis, 1900, 1);
    var x = lucht.band * _heuvel(t, 0, .17, .46) * math.max(.3, 1 + 14 * golfje) + glij.band * .18 * _heuvel(t, .02, .09, .26);
    final op = t - neer;
    if (op > -.010) x += plof.laag * 1.36 * val * (op < 0 ? .5 + .5 * math.cos(math.pi * op / .010) : math.exp(-op / .030));
    for (final b in buigjes) {
      final w = t - b.op;
      if (w > -b.lang) x += buig.band * b.hard * (w < 0 ? .5 + .5 * math.cos(math.pi * w / b.lang) : math.exp(-w / b.lang));
    }
    dak.door(x, 2300, 1.4);
    dak2.door(dak.laag, 2700, 1.2);
    uit[i] += dak2.laag;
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
  static const _uitgave = 2;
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
