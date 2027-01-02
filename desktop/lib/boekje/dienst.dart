/// Eén plek waar elk scherm, de server en de achtergrond hun boekjes vandaan halen.
///
/// Op de pc maakt [BoekjeMaker] ze, en blijven ze staan. Een toestel vraagt ze aan de pc en bewaart wat het bekeek. Is de pc
/// weg, dan maakt het toestel het boekje zelf.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../artwork.dart' show verkleindeHoesBuitenDeTekendraad;
import '../beeldmaat.dart' show imageSize;
import '../voorrang.dart';
import 'boekje.dart';
import 'knippen.dart' as knippen;
import 'maker.dart';
import 'paren.dart' show lijktHoes;
import 'verscherpen.dart';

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
  BoekjeDienst({
    required this.map,
    required this.maker,
    this.pc,
    bool Function()? zuinig,
    this.verscherp,
    bool Function()? scherpAan,
    this.kijkNa = knippen.kijkNa,
    this.hoogteVan = knippen.hoogteVan,
    this.log,
  })  : zuinig = zuinig ?? (() => false),
        scherpAan = scherpAan ?? (() => true);

  /// Die van deze app. De server en de schermen gebruiken dezelfde.
  static BoekjeDienst? vast;

  final Directory Function() map;
  final BoekjeMaker maker;

  /// Op een toestel: de pc, of null als er geen gekoppeld is. Op de pc zelf staat hier niets.
  final BoekjePc? Function()? pc;

  /// Mobiele data.
  final bool Function() zuinig;

  /// Op de pc: maakt van een kleine scan een scherpe bladzijde. Null als hier niets staat dat dat kan.
  final Verscherper? verscherp;

  /// Wil je dat? Uit: dan zie je de scan, ook van wat er al scherper was.
  final bool Function() scherpAan;
  final Future<int> Function(List<knippen.BewaardBlad> bladen) kijkNa;
  final Future<int?> Function(File blad) hoogteVan;
  final void Function(String)? log;

  @visibleForTesting
  Duration vraagPauze = const Duration(milliseconds: 1500);

  static const _naStoring = Duration(minutes: 10);

  final _standen = <String, ValueNotifier<BoekjeStand>>{};
  final _bezig = <String, Future<void>>{};

  /// Van alles wat loopt: wacht er iemand op?
  final _haast = <String, Haast>{};
  final _storingOp = <String, DateTime>{};
  final _bladen = <String, Future<Uint8List?>>{};

  /// Wat er nog scherper moet, op volgorde van binnenkomst.
  final _rij = <String, _Scherp>{};
  bool _scherpt = false, _motorWeg = false;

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
                : rustigAan(maak, haast: () => haast.nu));
        s.value = BoekjeStand(boekje: b, bezig: true);
      }
      _storingOp.remove(v.sleutel);
      if (pc == null && haast.nu) await _keurGeopend(v);
      s.value = BoekjeStand(boekje: s.value.boekje);
      if (pc == null) await scherper(v, kijkt: haast.nu);
    } catch (_) {
      _storingOp[v.sleutel] = DateTime.now();
      s.value = BoekjeStand(boekje: s.value.boekje, storing: true);
    }
  }

  // ── Scherper ───────────────────────────────────────────────────────────────

  /// Toont [b] van bladzijde [nr] de scherpere? Op een toestel zegt de pc dat.
  bool helder(Boekje b, int nr) => b.helder.contains(nr) && (pc != null || scherpAan());

  /// Is er nog iets te winnen, en kan en mag dat hier?
  bool kanScherper(Boekje b) =>
      pc == null && verscherp != null && !_motorWeg && scherpAan() && b.bestaat && b.klaar && !b.helderKlaar;

  /// Zet de kleine bladzijden van een boekje in de rij voor de motor. [kijkt]: iemand heeft het open, en dan gaat het voor.
  Future<void> scherper(BoekjeVraag v, {bool kijkt = false}) async {
    final b = await kijk(v);
    if (b == null || !kanScherper(b)) return;
    final al = _rij[v.sleutel] ??= _Scherp(v);
    al.kijkt |= kijkt;
    unawaited(_scherpRonde());
  }

  /// Wordt er nu aan dit boekje gewerkt, of staat het in de rij? Dan is dit klaar zodra het af is.
  Future<void>? scherpt(BoekjeVraag v) => _rij[v.sleutel]?.af.future;

  Future<void> _scherpRonde() async {
    if (_scherpt) return;
    _scherpt = true;
    try {
      while (_rij.isNotEmpty) {
        // Na elk groepje opnieuw kiezen: wat je net opende, hoeft niet te wachten op een heel boekje.
        final k = _rij.values.where((x) => x.kijkt).lastOrNull ?? _rij.values.first;
        var af = true;
        try {
          af = await _scherpGroep(k);
        } catch (e) {
          log?.call('${k.v.artiest} – ${k.v.album}: verscherpen ging mis: $e');
        }
        if (af) _rij.remove(k.v.sleutel)?.af.complete();
        if (!_motorWeg) continue;
        for (final x in _rij.values) {
          x.af.complete();
        }
        _rij.clear();
      }
    } finally {
      _scherpt = false;
    }
  }

  /// Een paar bladzijden. True als er niets meer te doen is.
  Future<bool> _scherpGroep(_Scherp k) async {
    final v = k.v, s = stand(v), map = _plek(v);
    var b = s.value.boekje;
    if (b == null || !b.klaar || !scherpAan()) return true;
    final nog = k.nog ??= await _kleine(b, map);
    final nu = nog.take(k.kijkt ? 2 : 4).toList();
    if (nu.isNotEmpty) {
      final r = await verscherp!([for (final i in nu) (van: Boekje.blad(map, i), naar: Boekje.helderBlad(map, i))]);
      if (r == null) {
        _motorWeg = true;
        log?.call('boekjes verscherpen: de motor draait hier niet');
        return true;
      }
      nog.removeRange(0, nu.length);
      final gelukt = {for (final (n, i) in nu.indexed) if (r[n]) i};
      for (final i in gelukt) {
        await _weg(File('${Boekje.blad(map, i).path}.klein'));
      }
      k.gelukt += gelukt.length;
      // Intussen opnieuw samengesteld: dan zijn dit niet meer de bladzijden.
      final na = s.value.boekje;
      if (na == null || na.versie != b.versie) return true;
      b = na.met(helder: {...na.helder, ...gelukt});
    }
    if (nog.isEmpty) b = b.met(helderKlaar: true);
    await b.schrijf(map);
    s.value = BoekjeStand(boekje: b, bezig: s.value.bezig, storing: s.value.storing);
    if (nog.isEmpty && k.gelukt > 0) log?.call('${v.artiest} – ${v.album}: ${k.gelukt} kleine bladzijden scherper gemaakt');
    return nog.isEmpty;
  }

  Future<List<int>> _kleine(Boekje b, Directory map) async {
    final uit = <int>[];
    for (final i in b.er.toList()..sort()) {
      if (b.helder.contains(i)) continue;
      final bytes = await _lees(Boekje.blad(map, i)), m = bytes == null ? null : imageSize(bytes);
      if (m != null && m.h < kKleineBladzijde) uit.add(i);
    }
    return uit;
  }

  // ── Nakijken ───────────────────────────────────────────────────────────────

  /// Kijkt een boekje (of "geen boekje") na dat van vóór de huidige [kBoekjeRegel] is, en stelt het zo nodig opnieuw samen. Tot dat gelukt is blijft
  /// het oude staan, en ook als er hetzelfde uitkomt. Gooit een [BoekjeStoring] als het archief net zwijgt.
  Future<void> keur(BoekjeVraag v) => _keurt[v.sleutel] ??= _keur(v).whenComplete(() {
        _keurt.remove(v.sleutel);
      });
  final _keurt = <String, Future<void>>{};

  /// Wordt dit boekje net nagekeken?
  bool keurt(BoekjeVraag v) => _keurt.containsKey(v.sleutel);

  /// Een toestel heeft het open: kijk het nu na, als dat nog moet. Zweeg het archief daarbij net, dan niet meteen weer.
  void keurNu(BoekjeVraag v) {
    if (pc == null && !keurt(v) && !zweeg(v) && _oud(stand(v).value.boekje)) unawaited(_keurGeopend(v));
  }

  static bool _oud(Boekje? b) => b != null && b.klaar && !b.bij;

  /// Wat er ligt blijft intussen leesbaar. Lukt het niet, dan doet de ronde het later.
  Future<void> _keurGeopend(BoekjeVraag v) async {
    try {
      await opnieuwVragen(() => metVoorrang(() => keur(v)));
    } catch (_) {
      _storingOp[v.sleutel] = DateTime.now();
    }
  }

  /// Moet dit als eerste nagekeken worden? Wat er van vóór de laatste regel ligt past niet bij je hoes of is niet te lezen, of iemand
  /// scande de cd in en jij hebt er een klein boekje van, of geen. Of het is een digitaal boekje, en de cd heeft er misschien meer.
  Future<bool> verdacht(BoekjeVraag v) async {
    final b = await kijk(v);
    if (b == null || !_oud(b)) return false;
    if (b.digitaal) return true;
    if (b.bestaat && (_pastNiet['${v.sleutel}|${b.versie}|${v.hoes?.length}'] ??= !await _jouwVoorkant(b, v, _plek(v)))) return true;
    final hoogte = await _hoogte(b, _plek(v));
    if (b.bestaat && hoogte < kTeKlein) return true;
    try {
      return hoogte < kKleineBladzijde && await maker.opInscanLijst(v);
    } on BoekjeStoring {
      return false;
    }
  }

  /// Hoe hoog de bladzijden zijn die er liggen, afgelezen aan de middelste. 0 zonder boekje; wat niet te lezen is, geldt als scherp.
  Future<int> _hoogte(Boekje b, Directory map) async {
    if (!b.bestaat) return 0;
    final er = b.er.toList()..sort();
    return (er.isEmpty ? null : await hoogteVan(Boekje.blad(map, er[er.length ~/ 2]))) ?? kBesteHoogte;
  }

  final _pastNiet = <String, bool>{};

  Future<void> _keur(BoekjeVraag v) async {
    final b = await kijk(v);
    if (b == null || !b.klaar || b.bij) return;
    final map = _plek(v), er = b.er.toList()..sort();
    final hoogte = await _hoogte(b, map);
    // Zwijgt er iemand die iets beters kan hebben, dan later nog eens.
    var later = false, ingescand = false;
    if (hoogte < kKleineBladzijde) {
      try {
        ingescand = await maker.opInscanLijst(v);
      } on BoekjeStoring {
        later = true;
      }
    }
    Boekje? digitaal;
    try {
      digitaal = await maker.digitaal(v);
    } on BoekjeStoring {
      if (!ingescand) rethrow;
    }
    // Een digitaal blaadje komt niet in de plaats van het hele boekje van de cd, en maakt er plaats voor.
    Boekje? beter;
    if (digitaal != null && b.bestaat && !b.digitaal && scanIsVoller(er.length, hoogte, digitaal)) {
      digitaal = null;
    } else if (digitaal != null) {
      final k = await maker.ofDeScan(v, digitaal);
      later |= k.regel != kBoekjeRegel;
      if (!k.digitaal) {
        (beter, digitaal) = (k, null);
      } else if (!listEquals(k.bladen, b.bladen) || hoogte * kScheeltEcht < kBesteHoogte) {
        digitaal = k;
      } else {
        final zelfde = b.met(regel: later ? kSamenRegel : kBoekjeRegel);
        await zelfde.schrijf(map);
        stand(v).value = BoekjeStand(boekje: zelfde);
        return;
      }
    }
    final voller = beter != null;
    final samen = b.bestaat && b.regel < kSamenRegel;
    final weg = digitaal != null || voller || !b.bestaat
        ? 0
        : await kijkNa([for (final i in er) (blad: Boekje.blad(map, i), helft: b.bladen[i]!.helft, vol: b.bladen[i]!.vol)]);
    final vreemd = digitaal == null && !voller && b.bestaat && !b.digitaal && !await _jouwVoorkant(b, v, map);
    // Het scherpste dat er bestaat. Had je er geen, dan is dertig dagen later weer zoeken genoeg, behalve als iemand hem inscande.
    if (digitaal == null && !voller && (b.bestaat ? hoogte < kHoogGenoeg : ingescand)) {
      final k = await maker.kies(v);
      final genoeg = k.bladen.nonNulls.length >= minstensBladzijden(er.length - weg, hoogte);
      if (k.bestaat && k.hoog >= minstensHoog(b.bron, k.bron, hoogte) && genoeg) {
        beter = k;
      } else {
        later |= k.regel != kBoekjeRegel;
      }
    }
    // Van vóór [kSamenRegel] en uit het archief altijd: of er toen een bladzijde te veel wegviel, zie je aan het boekje niet
    // meer. Bij Discogs is elke scan los, daar kon dat niet.
    Boekje? n;
    if (digitaal != null || beter != null || weg > 0 || vreemd || (samen && b.bron.startsWith('mb:'))) {
      final nieuw = Directory('${map.path}.nieuw');
      try {
        n = await maker.opnieuw(v, nieuw, oud: b, oudMap: map, met: digitaal ?? beter, vers: beter != null || hoogte * kScheeltEcht < kBesteHoogte);
        final anders = !listEquals(n.bladen, b.bladen);
        final hoogteNieuw = await _hoogte(n, nieuw);
        final scherper = hoogteNieuw >= minstensHoog(b.bron, n.bron, hoogte) &&
            n.er.length >= minstensBladzijden(er.length - weg, hoogte);
        final evenGoed = hoogteNieuw >= hoogte * .9 && n.er.length >= er.length - weg;
        final ruil = n.bestaat
            ? scherper || anders && (n.digitaal || voller && scanIsVoller(n.er.length, hoogteNieuw, b) || vreemd && n.bron != b.bron || (weg > 0 || samen) && evenGoed)
            : vreemd;
        if (ruil && !n.bestaat) await n.schrijf(nieuw);
        if (ruil) {
          // Lukt het wisselen niet omdat er net een bladzijde van gelezen wordt, dan blijft het op de lijst staan.
          if (!await _wissel(nieuw, map)) return;
          stand(v).value = BoekjeStand(boekje: n);
          final wat = !n.bestaat
              ? 'het boekje van ${b.bron} hoort er niet bij'
              : '${n.bron} in plaats van ${b.bestaat ? '${b.bron} ($hoogte punten)' : 'geen boekje'}';
          log?.call('${v.artiest} – ${v.album}: $wat');
          return;
        }
      } finally {
        try {
          if (await nieuw.exists()) await nieuw.delete(recursive: true);
        } on FileSystemException {
          // De volgende keer begint hij met een lege map.
        }
      }
    }
    final nagekeken = b.met(regel: n != null && n.bestaat ? n.regel : later ? kSamenRegel : kBoekjeRegel);
    await nagekeken.schrijf(map);
    stand(v).value = BoekjeStand(boekje: nagekeken);
  }

  /// Laat de voorste bladzijde zien dat dit het boekje bij je hoes is? Staat je eigen hoes voorop, dan bewijst dat niets.
  Future<bool> _jouwVoorkant(Boekje b, BoekjeVraag v, Directory map) async {
    if (v.hoes == null) return true; // niets om mee te vergelijken
    final h = b.bladen.first;
    if (h == null || h.vol.isEmpty) return false;
    final voor = await _lees(Boekje.blad(map, 0));
    return voor != null && lijktHoes(await knippen.hoesStukken(voor), await knippen.hoesStukken(v.hoes!)) >= kZelfdeHoes;
  }

  Future<bool> _wissel(Directory nieuw, Directory map) async {
    final oud = Directory('${map.path}.oud');
    for (var keer = 1;; keer++) {
      try {
        if (await oud.exists()) await oud.delete(recursive: true);
        await map.rename(oud.path);
        break;
      } on FileSystemException {
        if (keer == 10) return false;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    try {
      await nieuw.rename(map.path);
    } on FileSystemException {
      await oud.rename(map.path);
      return false;
    }
    try {
      await oud.delete(recursive: true);
    } on FileSystemException {
      // Een bladzijde wordt net gelezen; het opruimen vóór de volgende wissel neemt hem mee.
    }
    return true;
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
        final anders = {...?oud?.helder.difference(b.helder), if (oud != null) ...b.helder.difference(oud.helder)};
        if (oud != null && oud.versie != b.versie) {
          await _ruim(v);
        } else {
          // De pc toont van deze nu de scherpere, of juist weer de scan.
          for (final f in [for (final i in anders) Boekje.blad(_plek(v), i)]) {
            await _weg(f);
            await _weg(File('${f.path}.klein'));
          }
        }
        if (oud == null || oud.versie != b.versie || oud.klaar != b.klaar || anders.isNotEmpty) await b.schrijf(_plek(v));
        s.value = BoekjeStand(boekje: b, bezig: !b.klaar);
        if ((b.klaar && !(open && j['verscherpt'] == true)) || j['storing'] == true) return true;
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
    final heel = (pc == null && helder(b, nr) ? await _lees(Boekje.helderBlad(_plek(v), nr)) : null) ?? await _lees(groot);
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
      // Een kopie die nog beter wordt, blijft niet staan. Werd hij dat terwijl deze onderweg was, dan ook niet.
      final na = stand(v).value.boekje;
      final zelfde = na != null && na.versie == b.versie && na.helder.contains(nr) == b.helder.contains(nr);
      if (d != null && zelfde && b.scherp.contains(nr)) await _zet(klein ? kleintje : groot, d);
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

  Future<void> _weg(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // In gebruik: dan blijft hij nog even.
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

class _Scherp {
  _Scherp(this.v);
  final BoekjeVraag v;
  final af = Completer<void>();
  bool kijkt = false;
  List<int>? nog;
  int gelukt = 0;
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
      // Een boekje van een andere plaat is erger dan geen boekje.
      await _nakijken(await _verdacht(lijst));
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
      over += await _nakijken(lijst);
    } finally {
      _loopt = false;
    }
    if (gemaakt + geen + over > 0) {
      log?.call('boekjes: $gemaakt klaargezet, $geen zonder boekje, $over voor de volgende ronde$waarom');
    }
    if (weerNa case final d? when over > 0) _weer = Timer(d, () => unawaited(ronde()));
    return (gemaakt: gemaakt, geen: geen, over: over);
  }

  Future<List<BoekjeVraag>> _verdacht(List<BoekjeVraag> lijst) async {
    final uit = <BoekjeVraag>[];
    for (final v in lijst) {
      if (!mag()) break;
      if (await dienst.verdacht(v)) uit.add(v);
    }
    return uit;
  }

  /// Wat er al lag: ligt er een cd tussen, en kan het scherper? Eén boekje tegelijk, na wat er nog niet was. Geeft terug van
  /// hoeveel het archief net zweeg.
  Future<int> _nakijken(List<BoekjeVraag> lijst) async {
    var over = 0;
    for (final v in lijst) {
      final b = await dienst.kijk(v);
      if (b == null || !b.klaar) continue;
      final keur = !b.bij && over < _storingenOpRij;
      if (!keur && !dienst.kanScherper(b)) continue;
      if (!mag()) return over + 1;
      if (keur) {
        try {
          await zonderVoorrang(() => dienst.keur(v));
        } on BoekjeStoring {
          over++;
        }
      }
      await dienst.scherper(v);
      await dienst.scherpt(v);
      if (adem > Duration.zero) await Future<void>.delayed(adem);
    }
    return over;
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
