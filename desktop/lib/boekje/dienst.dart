/// Eén plek waar elk scherm, de server en de achtergrond hun boekjes vandaan halen.
///
/// Op de pc maakt [BoekjeMaker] ze, en blijven ze staan. Een toestel vraagt ze aan de pc en bewaart wat het bekeek. Is de pc
/// weg, dan maakt het toestel het boekje zelf.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../artwork.dart' show verkleindeHoesBuitenDeTekendraad;
import '../voorrang.dart';
import 'boekje.dart';
import 'maker.dart';

/// De pc, vanaf een toestel gezien. Gooit als hij niet antwoordt.
abstract interface class BoekjePc {
  /// Null als de pc het album niet kent; `{'zoekt': true}` zolang hij nog niet weet of er een boekje is.
  /// `{'storing': true}` als het archief hem niet antwoordde; met [opnieuw] probeert hij het dan nog eens.
  Future<Map<String, dynamic>?> boekje(String albumId, {required bool openen, bool opnieuw = false});
  Future<Uint8List?> boekjeBlad(String albumId, int nr, {required bool klein});
}

@immutable
class BoekjeStand {
  const BoekjeStand({this.boekje, this.bezig = false, this.storing = false});
  final Boekje? boekje;
  final bool bezig;

  /// Geen enkele bron antwoordde de laatste keer.
  final bool storing;

  bool get bestaat => boekje?.bestaat ?? false;
}

/// Zo hoog is een bladzijde op mobiele data: ongeveer 150 KB.
const kKleinBlad = 900;

class BoekjeDienst {
  BoekjeDienst({required this.map, required this.maker, this.pc, bool Function()? zuinig}) : zuinig = zuinig ?? (() => false);

  /// Die van deze app. De server en de schermen gebruiken dezelfde.
  static BoekjeDienst? vast;

  final Directory Function() map;
  final BoekjeMaker maker;

  /// Op een toestel: de pc, of null als er geen gekoppeld is. Op de pc zelf staat hier niets.
  final BoekjePc? Function()? pc;

  /// Mobiele data.
  final bool Function() zuinig;

  @visibleForTesting
  Duration vraagPauze = const Duration(milliseconds: 1500);

  static const _naStoring = Duration(minutes: 10);

  final _standen = <String, ValueNotifier<BoekjeStand>>{};
  final _bezig = <String, Future<void>>{};

  /// Van alles wat loopt: wacht er iemand op?
  final _haast = <String, Haast>{};
  final _storingOp = <String, DateTime>{};
  final _bladen = <String, Future<Uint8List?>>{};

  Directory _plek(BoekjeVraag v) => Directory('${map().path}${Platform.pathSeparator}${v.sleutel}');

  ValueNotifier<BoekjeStand> stand(BoekjeVraag v) => _standen.putIfAbsent(v.sleutel, () => ValueNotifier(const BoekjeStand()));

  /// Wat er op schijf staat, zonder iets op te halen.
  Future<Boekje?> kijk(BoekjeVraag v) async {
    final s = stand(v);
    if (s.value.boekje != null) return s.value.boekje;
    final b = await Boekje.lees(_plek(v));
    if (b != null && !b.verlopen(DateTime.now()) && s.value.boekje == null) {
      s.value = BoekjeStand(boekje: b, bezig: s.value.bezig);
    }
    return s.value.boekje;
  }

  /// Zorgt dat het boekje er komt. Loopt er al een, dan wacht dit daarop. [openen]: iemand wil het nu lezen, en dan gaat wat al
  /// loopt ook harder. [stil]: er kijkt niemand naar, dit is voor straks.
  Future<void> zorg(BoekjeVraag v, String albumId, {bool openen = false, bool stil = false}) {
    final loopt = _bezig[v.sleutel];
    if (loopt != null) {
      if (openen) _haast[v.sleutel]?.leest();
      return loopt;
    }
    if (!openen && zweeg(v)) return Future.value();
    final haast = _haast[v.sleutel] = Haast(kijkt: !stil, leest: openen);
    final f = _zorg(v, albumId, haast);
    _bezig[v.sleutel] = f;
    return f.whenComplete(() {
      _bezig.remove(v.sleutel);
      _haast.remove(v.sleutel);
    });
  }

  /// Zweeg het archief net, en begint een gewone vraag daarom niet opnieuw?
  bool zweeg(BoekjeVraag v) {
    final sinds = _storingOp[v.sleutel];
    return sinds != null && !_bezig.containsKey(v.sleutel) && DateTime.now().difference(sinds) < _naStoring;
  }

  Future<void> _zorg(BoekjeVraag v, String albumId, Haast haast) async {
    final s = stand(v);
    await kijk(v);
    s.value = BoekjeStand(boekje: s.value.boekje, bezig: true);
    try {
      final hier = pc == null || !await _vanPc(v, albumId, haast, s);
      // Zonder pc op mobiele data: alleen als je het zelf opent, want dan zoekt en haalt dit toestel alles.
      if (hier && (pc == null || haast.nu || !zuinig())) {
        Future<Boekje> maak() =>
            maker.maak(v, _plek(v), haast: haast, opStand: (b) => s.value = BoekjeStand(boekje: b, bezig: true));
        final b = await (haast.nu
            ? opnieuwVragen(() => metVoorrang(maak))
            : haast.kijkt
                ? metVoorrang(maak)
                : maak());
        s.value = BoekjeStand(boekje: b, bezig: true);
      }
      _storingOp.remove(v.sleutel);
      s.value = BoekjeStand(boekje: s.value.boekje);
    } catch (_) {
      _storingOp[v.sleutel] = DateTime.now();
      s.value = BoekjeStand(boekje: s.value.boekje, storing: true);
    }
  }

  /// Vraagt het aan de pc. False als die er niet is of het album niet kent.
  Future<bool> _vanPc(BoekjeVraag v, String albumId, Haast haast, ValueNotifier<BoekjeStand> s) async {
    final p = pc!();
    if (p == null || albumId.isEmpty) return false;
    // Wie het boekje openheeft, wacht tot het af is. Een knop vraagt het een paar keer en laat het dan aan de pc.
    var gezegd = false;
    for (var keer = 0; keer < (haast.nu ? 120 : 6); keer++) {
      final open = haast.nu;
      final Map<String, dynamic>? j;
      try {
        j = await p.boekje(albumId, openen: open, opnieuw: open && !gezegd);
        gezegd |= open;
      } catch (_) {
        // Wat er al stond, blijft bruikbaar.
        if (s.value.bestaat) return true;
        return false;
      }
      if (j == null) return false;
      // Het archief antwoordde de pc niet. Blijven vragen helpt niet: dit toestel zou dezelfde stilte horen.
      if (j['storing'] == true && j['bladen'] == null) throw const BoekjeStoring('pc');
      if (j['zoekt'] != true) {
        final b = Boekje.vanToestel(j);
        if (b == null) return false;
        final oud = await Boekje.lees(_plek(v));
        if (oud != null && oud.versie != b.versie) await _ruim(v);
        if (oud == null || oud.versie != b.versie || oud.klaar != b.klaar) await b.schrijf(_plek(v));
        s.value = BoekjeStand(boekje: b, bezig: true);
        if (b.klaar || j['storing'] == true) return true;
      }
      // Gaat het boekje open terwijl de knop nog rustig vroeg, dan hoort de pc dat meteen.
      await (open
          ? Future<void>.delayed(vraagPauze)
          : Future.any([Future<void>.delayed(vraagPauze * (4 + 4 * keer)), haast.straks]));
    }
    return true;
  }

  Future<void> _ruim(BoekjeVraag v) async {
    try {
      await _plek(v).delete(recursive: true);
    } on FileSystemException {
      // In gebruik: de nieuwe bladzijden overschrijven de oude.
    }
  }

  /// De bytes van bladzijde [nr], geteld vanaf 0. Null als die leeg is of er nog niet is.
  Future<Uint8List?> blad(BoekjeVraag v, String albumId, int nr, {bool? klein}) {
    final kl = klein ?? (pc != null && zuinig());
    return _bladen.putIfAbsent('${v.sleutel}|$nr|$kl', () => _blad(v, albumId, nr, kl))
      ..whenComplete(() {
        _bladen.remove('${v.sleutel}|$nr|$kl');
      }).ignore();
  }

  Future<Uint8List?> _blad(BoekjeVraag v, String albumId, int nr, bool klein) async {
    final b = await kijk(v);
    if (b == null || nr < 0 || nr >= b.bladen.length || b.bladen[nr] == null) return null;
    final groot = Boekje.blad(_plek(v), nr), kleintje = File('${groot.path}.klein');
    final heel = await _lees(groot);
    final p = pc?.call();
    if (heel != null && (pc != null || !klein)) return heel;
    if (klein) {
      final k = await _lees(kleintje);
      if (k != null) return k;
    }
    if (heel != null) {
      // De pc maakt de kleine zelf, één keer.
      final k = await verkleindeHoesBuitenDeTekendraad(heel, kKleinBlad) ?? heel;
      if (b.scherp.contains(nr)) await _zet(kleintje, k);
      return k;
    }
    if (p == null || albumId.isEmpty) return klein ? null : _lees(kleintje);
    try {
      final d = await p.boekjeBlad(albumId, nr, klein: klein);
      // Een kopie die nog beter wordt, blijft niet staan.
      if (d != null && b.scherp.contains(nr)) await _zet(klein ? kleintje : groot, d);
      return d ?? await _lees(kleintje);
    } catch (_) {
      return _lees(kleintje);
    }
  }

  Future<Uint8List?> _lees(File f) async {
    try {
      return await f.exists() ? await f.readAsBytes() : null;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _zet(File f, Uint8List b) async {
    try {
      await f.parent.create(recursive: true);
      final deel = File('${f.path}.deel');
      await deel.writeAsBytes(b);
      await deel.rename(f.path);
    } on FileSystemException {
      // Niet kunnen bewaren is geen reden om de bladzijde niet te tonen.
    }
  }
}

/// Haalt op de pc rustig de boekjes van je hele bibliotheek, één album tegelijk.
class BoekjeVeeg {
  BoekjeVeeg({
    required this.dienst,
    required this.vragen,
    required this.mag,
    this.adem = const Duration(seconds: 4),
    this.weerNa,
    this.log,
  });

  final BoekjeDienst dienst;

  /// Wat het eerst moet, staat vooraan.
  final List<BoekjeVraag> Function() vragen;
  final bool Function() mag;
  final Duration adem;

  /// Bleef er iets over, dan begint na deze tijd vanzelf een nieuwe ronde.
  ///
  /// Oudejaarsavond 2026: om 23:19 stopte de ronde met nog 935 albums te gaan, en de volgende kwam pas zes uur later.
  /// MusicBrainz en Discogs zeggen vaak maar even "druk".
  final Duration? weerNa;
  final void Function(String)? log;
  bool _loopt = false;
  Timer? _weer;

  /// Hoe vaak een album al stoorde: dat komt achteraan, anders houden drie lastige albums de rest voorgoed tegen.
  final _stoorde = <String, int>{};

  void stop() => _weer?.cancel();

  /// Zoveel storingen op rij betekent dat het netwerk weg is.
  static const _storingenOpRij = 3;

  Future<({int gemaakt, int geen, int over})> ronde() async {
    if (_loopt) return (gemaakt: 0, geen: 0, over: 0);
    _loopt = true;
    _weer?.cancel();
    var gemaakt = 0, geen = 0, storing = 0, over = 0;
    var waarom = '';
    try {
      final alles = vragen();
      final keren = {for (final v in alles) _stoorde[v.sleutel] ?? 0}.toList()..sort();
      final lijst = [
        for (final k in keren)
          for (final v in alles)
            if ((_stoorde[v.sleutel] ?? 0) == k) v,
      ];
      for (final (i, v) in lijst.indexed) {
        final al = await dienst.kijk(v);
        if (al != null && al.klaar && !al.verlopen(DateTime.now())) continue;
        if (!mag() || storing >= _storingenOpRij) {
          waarom = storing >= _storingenOpRij ? ' ($storing storingen op rij)' : ' (de bibliotheek wordt nagekeken)';
          over += await _nogOver(lijst.skip(i));
          break;
        }
        await zonderVoorrang(() => dienst.zorg(v, '', stil: true));
        final s = dienst.stand(v).value;
        if (s.storing || s.boekje == null) {
          storing++;
          over++;
          _stoorde[v.sleutel] = (_stoorde[v.sleutel] ?? 0) + 1;
        } else {
          storing = 0;
          _stoorde.remove(v.sleutel);
          s.bestaat ? gemaakt++ : geen++;
        }
        if (adem > Duration.zero) await Future<void>.delayed(adem);
      }
    } finally {
      _loopt = false;
    }
    if (gemaakt + geen + over > 0) {
      log?.call('boekjes: $gemaakt klaargezet, $geen zonder boekje, $over voor de volgende ronde$waarom');
    }
    if (weerNa case final d? when over > 0) _weer = Timer(d, () => unawaited(ronde()));
    return (gemaakt: gemaakt, geen: geen, over: over);
  }

  Future<int> _nogOver(Iterable<BoekjeVraag> rest) async {
    var n = 0;
    for (final v in rest) {
      final b = await dienst.kijk(v);
      if (b == null || !b.klaar || b.verlopen(DateTime.now())) n++;
    }
    return n;
  }
}
