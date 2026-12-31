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

/// Zoveel verschillende geluiden: drie voor één blad, het laatste voor een stapeltje.
const kRitsels = 4;

/// Een wav van papier. [nr] onder drie: één blad dat omslaat. Drie: meer bladen na elkaar.
Uint8List maakRitsel(int nr) {
  final stapel = nr == kRitsels - 1, r = math.Random(31 + nr * 7);
  final duur = stapel ? .5 : .30 + nr * .03, n = (duur * _tempo).round();
  final uit = Float64List(n);
  // Kreukjes: korte tikken papier, dicht bij elkaar als het blad los komt en weer als het neervalt.
  final tikken = [
    for (var i = 0; i < (stapel ? 70 : 34); i++)
      (
        op: (stapel ? r.nextDouble() : (r.nextDouble() < .6 ? r.nextDouble() * .55 : .6 + r.nextDouble() * .3)) * n,
        hard: math.pow(r.nextDouble(), 2.2) * .8 + .1,
        lang: 18 + r.nextInt(130),
      ),
  ];
  double laag = 0, vorig = 0, zacht = 0;
  for (var i = 0; i < n; i++) {
    final t = i / n;
    var kracht = .22 * math.sin(math.pi * math.pow(t, .7)).abs();
    for (final k in tikken) {
      final d = i - k.op;
      if (d >= 0 && d < k.lang * 5) kracht += k.hard * math.exp(-d / k.lang);
    }
    // Ruis zonder bas en zonder scherpe top: zo klinkt papier.
    final ruis = r.nextDouble() * 2 - 1;
    laag += .55 * (ruis - laag);
    final hoog = laag - vorig;
    vorig = laag;
    zacht += .6 * (hoog - zacht);
    // Rustig in, en op nul uit: anders tikt de luidspreker.
    final rand = math.min(1.0, math.min(i / 120, (n - 1 - i) / 900));
    uit[i] = zacht * kracht * rand;
  }
  final top = uit.fold(0.0, (a, b) => math.max(a, b.abs()));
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
  // Zacht: een kwart van wat kan. Je hoort het naast je muziek, niet erboven.
  for (var i = 0; i < n; i++) {
    wav.setInt16(44 + i * 2, (uit[i] / top * .25 * 32767).round(), Endian.little);
  }
  return wav.buffer.asUint8List();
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
  static const _uitgave = 1;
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
