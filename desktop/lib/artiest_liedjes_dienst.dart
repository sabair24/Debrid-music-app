/// Haalt en bewaart de liedjes van een artiest ([ArtiestLiedjes]), voor het zoeken op de artiestenpagina.
///
/// **Op de pc, en één keer.** De pc vraagt MusicBrainz blad na blad en bewaart het; een ander toestel vraagt het de pc
/// (`/api/artiestliedjes`), zoals de discografie. Zonder pc haalt het toestel het zelf. Gemeten op 30-12-2026: Angus & Julia
/// Stone 101 uitgaven in 3 vragen, 97 KB, 8 s; Michael Jackson 836 uitgaven, een vraag of dertien.
///
/// Het begint zodra de artiestenpagina er staat, zonder voorrang ([zonderVoorrang]); typ je in het zoekveld, dan met.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'artiest_liedjes.dart';
import 'cachesleutel.dart';
import 'organize.dart' show artistKey;
import 'voorrang.dart';

/// Zo vaak vraagt hij hetzelfde blad na elkaar, bovenop de herkansingen van [MusicBrainzService] zelf. Op 30-12-2026 zei
/// MusicBrainz op 4 van de 12 vragen "busy".
const kLiedjesPogingen = 4;

/// Hoogstens zoveel bladen. Elvis Presley heeft meer dan 3000 uitgaven; daarna staat er dat het niet alles is.
const kLiedjesBladen = 80;

/// Na zo lang opnieuw: dan kan er een plaat bij gekomen zijn.
const kLiedjesVers = Duration(days: 7);

/// Waar het ophalen staat.
@immutable
class LiedjesStand {
  const LiedjesStand({
    this.lijst,
    this.bezig = false,
    this.klaar = 0,
    this.totaal = 0,
    this.mislukt = false,
    this.onbekend = false,
  });

  /// Wat er al is, ook terwijl de rest nog komt. Null: nog niets.
  final ArtiestLiedjes? lijst;
  final bool bezig;

  /// Hoeveel uitgaven er bekeken zijn, van hoeveel (0: nog niet bekend).
  final int klaar, totaal;

  /// MusicBrainz bleef zwijgen.
  final bool mislukt;

  /// Niet bekend wie dit bij MusicBrainz is.
  final bool onbekend;
}

typedef LiedBlad = ({List<dynamic> uitgaven, int totaal});

class ArtiestLiedjesDienst {
  ArtiestLiedjesDienst({
    required this.blad,
    required this.wie,
    required this.map,
    this.vanDePc,
    DateTime Function()? nu,
    Future<void> Function(Duration)? wacht,
  }) : _nu = nu ?? DateTime.now,
       _wacht = wacht ?? Future<void>.delayed;

  /// Die van de app; null in een toets die er geen zet.
  static ArtiestLiedjesDienst? vast;

  /// De uitgaven vanaf [vanaf], of null als MusicBrainz niet antwoordde.
  final Future<LiedBlad?> Function(String mbid, int vanaf) blad;

  /// Het MusicBrainz-nummer van deze artiest, of null.
  final Future<String?> Function(String naam) wie;

  /// De map van de app.
  final String Function() map;

  /// Op een toestel: vraag het de pc. Null op de pc zelf. [gezien]: zie [voorToestel].
  final Future<Map<String, dynamic>?> Function(String naam, int gezien)? vanDePc;
  final DateTime Function() _nu;
  final Future<void> Function(Duration) _wacht;

  final _per = <String, _Loop>{};

  /// De stand voor [naam]; begint te halen als dat nodig is. [voorrang]: er zoekt nu iemand.
  ValueListenable<LiedjesStand> volg(String naam, {bool voorrang = false}) {
    final k = artistKey(naam);
    final l = _per.remove(k) ?? _Loop();
    _per[k] = l; // de laatst gebruikte achteraan
    // Een grote artiest is een paar MB: alleen de laatste paar blijven in het geheugen, de rest staat op schijf.
    while (_per.length > 4) {
      final oud = _per.entries.where((e) => !e.value.stand.value.bezig && e.key != k).firstOrNull;
      if (oud == null) break;
      _per.remove(oud.key);
    }
    if (voorrang) l.voorrang = true;
    final s = l.stand.value;
    final vers = s.lijst != null && s.lijst!.volledig && _nu().difference(s.lijst!.opgehaald) < kLiedjesVers;
    if (!s.bezig && !vers && !s.onbekend) {
      l.stand.value = LiedjesStand(lijst: s.lijst, bezig: true, klaar: s.klaar, totaal: s.totaal);
      unawaited(_haal(naam, l));
    }
    return l.stand;
  }

  /// De artiestenpagina staat er: alvast beginnen, zodat het er is als je zoekt. Een toestel vraagt alleen de pc om te
  /// beginnen; de lijst zelf komt pas over de lijn als er gezocht wordt.
  void warm(String naam) {
    final pc = vanDePc;
    if (pc == null) {
      volg(naam);
    } else {
      pc(naam, -1).ignore();
    }
  }

  /// Wat de pc een toestel geeft: wat er al is, en of er nog meer komt. Begint te halen als het er niet is.
  ///
  /// [gezien]: hoeveel uitgaven het toestel al kreeg. Is er nog niets bij gekomen, dan gaat de lijst niet nog eens over de
  /// lijn. -1: alleen beginnen ([warm]).
  Future<Map<String, dynamic>> voorToestel(String naam, [int gezien = 0]) async {
    if (gezien < 0) {
      volg(naam);
      return const {'begonnen': true};
    }
    final v = volg(naam, voorrang: true);
    // Even wachten: meestal staat het op schijf, en dan is het in één vraag klaar.
    for (var i = 0; i < 30 && v.value.bezig && v.value.lijst == null; i++) {
      await _wacht(const Duration(milliseconds: 50));
    }
    final s = v.value;
    return {
      'bezig': s.bezig,
      'klaar': s.klaar,
      'totaal': s.totaal,
      'mislukt': s.mislukt,
      'onbekend': s.onbekend,
      if (!s.bezig || gezien == 0 || s.klaar != gezien) 'lijst': s.lijst?.naarJson(),
    };
  }

  Future<void> _haal(String naam, _Loop l) async {
    try {
      final f = File(
        '${map()}${Platform.pathSeparator}artiestliedjes'
        '${Platform.pathSeparator}${fnv1a('liedjes|v1|${artistKey(naam)}')}.json',
      );
      if (l.stand.value.lijst == null) {
        final j = await _lees(f);
        final lijst = j == null ? null : ArtiestLiedjes.uitJson(j);
        if (lijst != null) {
          final vers = _nu().difference(lijst.opgehaald) < kLiedjesVers;
          l.stand.value = LiedjesStand(lijst: lijst, bezig: !vers, klaar: 0, totaal: 0);
          if (vers) return;
        }
      }
      if (vanDePc != null && await _viaPc(naam, l, f)) return;
      await _zelf(naam, l, f);
    } catch (_) {
      l.stand.value = LiedjesStand(lijst: l.stand.value.lijst, mislukt: true);
    }
  }

  /// Vraagt de pc tot die klaar is. Onwaar: geen pc, of hij viel weg; dan haalt dit toestel het zelf.
  Future<bool> _viaPc(String naam, _Loop l, File f) async {
    var gezien = 0;
    for (var i = 0; i < 200; i++) {
      final j = await vanDePc!(naam, gezien);
      if (j == null) return false;
      final ruw = j['lijst'];
      final lijst = ruw is Map<String, dynamic> ? ArtiestLiedjes.uitJson(ruw) : null;
      final bezig = j['bezig'] == true;
      int getal(String k) => (j[k] as num?)?.toInt() ?? 0;
      if (!bezig && lijst != null && lijst.volledig) await _schrijf(f, lijst);
      l.stand.value = LiedjesStand(
        lijst: lijst ?? l.stand.value.lijst,
        bezig: bezig,
        klaar: getal('klaar'),
        totaal: getal('totaal'),
        mislukt: j['mislukt'] == true,
        onbekend: j['onbekend'] == true,
      );
      if (!bezig) return true;
      if (lijst != null) gezien = getal('klaar');
      await _wacht(const Duration(milliseconds: 1500));
    }
    return false;
  }

  Future<void> _zelf(String naam, _Loop l, File f) async {
    final id = l.mbid ??= await _met(l, () => wie(naam));
    if (id == null || id.isEmpty) {
      l.stand.value = LiedjesStand(lijst: l.stand.value.lijst, onbekend: true);
      return;
    }
    // Een vorige keer halverwege gestopt: verder waar hij was.
    final b = l.bouwer ??= LiedjesBouwer();
    // Is er een oude, volledige lijst, dan blijft die staan tot de nieuwe af is.
    final oud = l.stand.value.lijst;
    ArtiestLiedjes? toon({required bool volledig}) =>
        oud != null && oud.volledig && !volledig ? oud : b.klaar(opgehaald: _nu(), volledig: volledig);
    var totaal = 0, mis = 0;
    for (var n = 0; n < kLiedjesBladen; n++) {
      final r = await _met(l, () => blad(id, b.gezien));
      if (r == null) {
        if (++mis >= kLiedjesPogingen) {
          l.stand.value = LiedjesStand(
            lijst: b.gezien == 0 ? oud : toon(volledig: false),
            klaar: b.gezien,
            totaal: totaal,
            mislukt: true,
          );
          return;
        }
        await _wacht(Duration(seconds: 2 * mis));
        continue;
      }
      mis = 0;
      totaal = r.totaal;
      b.voegToe(r.uitgaven);
      if (r.uitgaven.isEmpty || b.gezien >= totaal) {
        final lijst = b.klaar(opgehaald: _nu(), volledig: true);
        l.bouwer = null;
        await _schrijf(f, lijst);
        l.stand.value = LiedjesStand(lijst: lijst, klaar: totaal, totaal: totaal);
        return;
      }
      l.stand.value = LiedjesStand(lijst: toon(volledig: false), bezig: true, klaar: b.gezien, totaal: totaal);
    }
    l.stand.value = LiedjesStand(lijst: toon(volledig: false), klaar: b.gezien, totaal: totaal, mislukt: true);
  }

  T _met<T>(_Loop l, T Function() werk) => l.voorrang ? metVoorrang(werk) : zonderVoorrang(werk);

  static Future<Map<String, dynamic>?> _lees(File f) async {
    try {
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _schrijf(File f, ArtiestLiedjes l) async {
    try {
      await f.parent.create(recursive: true);
      final nieuw = File('${f.path}.nieuw');
      await nieuw.writeAsString(jsonEncode(l.naarJson()));
      await nieuw.rename(f.path);
    } catch (_) {
      /* dan de volgende keer opnieuw */
    }
  }
}

class _Loop {
  final stand = ValueNotifier<LiedjesStand>(const LiedjesStand());
  bool voorrang = false;
  String? mbid;
  LiedjesBouwer? bouwer;
}
