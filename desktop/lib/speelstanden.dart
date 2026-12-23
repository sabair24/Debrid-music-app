import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gedeelde_ops.dart';
import 'lan/state_store.dart';
import 'models.dart';
import 'schudvolgorde.dart';
import 'smaak.dart' show Sturing, gekozenArtiest;

/// Hoe vaak en hoe lang geleden je een nummer werkelijk beluisterd hebt.
///
/// **De cijfers lagen er al en werden door niemand gelezen.** [LanStateStore.plays] bewaart sinds
/// maanden `{trackId: {count, lastPlayedMs}}` in `state.json`, gedeeld tussen al je toestellen, met
/// opslag en endpoints. Er was geen enkele lezer: een zoektocht door de hele broncode gaf alleen de
/// winkel zelf en één toets. Dit is die lezer, en tegelijk de schrijver die op een telefoon ontbrak.
///
/// **Twee gaten die hier dichtgaan.** `player.onPlayed` hing alleen ingehangen binnen
/// `if (mode.owner)`, dus een gekoppelde telefoon telde nooit een beluistering — en juist daar wordt
/// het meest geluisterd. En de client haalde `/api/state` wel op maar gooide `plays` weg.
///
/// **Eén weg voor beide kanten**, net als bij `Favorieten`: op de pc rechtstreeks in de winkel, op
/// een telefoon dezelfde op over de lijn naar `/api/state/ops`. Die op (`played`) bestaat al aan de
/// pc-kant, dus dit werkt ook tegen een pc die nog niet bijgewerkt is.
class Speelstanden extends GedeeldeOps {
  Speelstanden();

  /// Van pad naar het id dat de gedeelde staat gebruikt.
  ///
  /// **Ingehangen en niet zelf uitgerekend.** Op de pc is dat een hash over het pad ten opzichte van
  /// de muziekmap; op een telefoon staat het id al ín de stream-URL en valt er niets te rekenen.
  /// `Favorieten.wortel` doet dat laatste niet, en daar is het gevolg dat `idVanTrack` op elke
  /// client null geeft — per-nummer favorieten zijn daar stilletjes dood. Die fout hier niet
  /// herhalen.
  String? Function(String path)? idVanPad;

  /// Wat een client van de pc kreeg. Op de pc blijft dit leeg en wordt [winkel] gelezen.
  final Map<String, Speelstand> _vanPc = {};

  /// Op een client: waar dit alles bewaard wordt — wat de pc gaf, wat er ergens opende, en wat hier klonk terwijl de pc
  /// het niet aannam ([_hierGehoord]). Null: niets bewaren (de pc, een toets).
  ///
  /// **Waarom (Saber, 03-11-2026: "Geheugen op de gsm").** Stond de pc uit, dan wist de gsm niets meer: het schudlogboek
  /// zei "nooit gehoord 1750 (in de eerste 100: 100)", en een nieuwe shuffle had niet geweten wat je de dagen ervoor
  /// hoorde.
  String? bestand;

  /// De ronde zoals de pc hem gaf (Saber, 11-12-2026: "eerst alles één keer"): sinds wanneer, en de korte id's
  /// ([kortId]) van wat sindsdien ergens opende. Null: de pc kent (nog) geen ronde, en dan schudt alles zoals vroeger.
  int? _rondeBegin;
  final Set<String> _rondeAl = {};

  /// Overslaan zoals de pc het gaf (kort id → [overslaanCijfer]), plus wat hier sindsdien overgeslagen werd.
  final Map<String, int> _overslaanCijfers = {};

  /// Wat hier klonk terwijl de pc het niet aannam (id → ms): telt mee tot de pc het zelf weet, hoogstens [_hierBewaren].
  final Map<String, int> _hierGehoord = {};
  static const _hierBewaren = Duration(days: 7);
  Timer? _bewaren;

  /// Hoe lang na een wijziging er bewaard wordt: een rits meldingen is één keer schrijven.
  @visibleForTesting
  Duration bewaarNa = const Duration(seconds: 5);

  /// Lezen wat [bestand] bewaarde. Vóór de pc antwoordt; wat de pc daarna geeft, gaat voor ([vanServer]).
  Future<void> laad() async {
    final b = bestand;
    if (b == null) return;
    try {
      final f = File(b);
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      final plays = j['plays'];
      if (plays is Map && _vanPc.isEmpty) {
        for (final e in plays.entries) {
          final v = e.value;
          if (v is List && v.length == 2) {
            _vanPc['${e.key}'] = Speelstand(aantal: (v[0] as num).toInt(), laatstMs: (v[1] as num).toInt());
          }
        }
      }
      final geopend = j['geopend'];
      if (geopend is Map) {
        for (final e in geopend.entries) {
          final at = (e.value as num?)?.toInt() ?? 0;
          if (at > (_geopend['${e.key}'] ?? 0)) _geopend['${e.key}'] = at;
        }
      }
      final ronde = j['ronde'];
      if (ronde is Map && _rondeBegin == null) {
        final b = (ronde['begin'] as num?)?.toInt() ?? 0;
        if (b > 0) {
          _rondeBegin = b;
          _rondeAl.addAll([for (final x in (ronde['al'] as List? ?? const [])) '$x']);
        }
      }
      final overgeslagen = j['overgeslagen'];
      if (overgeslagen is Map && _overslaanCijfers.isEmpty) {
        overgeslagen.forEach((k, v) {
          if (v is num && v > 0) _overslaanCijfers['$k'] = v.toInt().clamp(0, 9).toInt();
        });
      }
      final hier = j['hier'];
      if (hier is Map) {
        for (final e in hier.entries) {
          _hierGehoord['${e.key}'] = (e.value as num?)?.toInt() ?? 0;
        }
      }
      notifyListeners();
    } catch (_) {/* een kapot bestand: dan zoals vroeger, alleen wat de pc geeft */}
  }

  void _bewaarStraks() {
    final b = bestand;
    if (b == null) return;
    _bewaren?.cancel();
    _bewaren = Timer(bewaarNa, () async {
      final grens = nu - _hierBewaren.inMilliseconds;
      _hierGehoord.removeWhere((_, ms) => ms < grens);
      _geopend.removeWhere((_, at) => at < nu - kSchudWeg.inMilliseconds);
      try {
        final tmp = File('$b.tmp');
        await tmp.writeAsString(jsonEncode({
          'plays': {for (final e in _vanPc.entries) e.key: [e.value.aantal, e.value.laatstMs]},
          'geopend': _geopend,
          'hier': _hierGehoord,
          if (_rondeBegin != null) 'ronde': {'begin': _rondeBegin, 'al': _rondeAl.toList()},
          if (_overslaanCijfers.isNotEmpty) 'overgeslagen': _overslaanCijfers,
        }));
        await tmp.rename(b);
      } catch (_) {/* de volgende keer */}
    });
  }

  /// Overnemen wat `/api/state` meestuurde. Alleen op een client.
  void vanServer(Map<String, dynamic> plays) {
    final nieuw = <String, Speelstand>{};
    for (final e in plays.entries) {
      final m = e.value;
      if (m is! Map) continue;
      nieuw[e.key] = Speelstand(
        aantal: (m['count'] as num?)?.toInt() ?? 0,
        laatstMs: (m['lastPlayedMs'] as num?)?.toInt() ?? 0,
      );
    }
    // Alleen melden als er werkelijk iets veranderde: dit komt bij elke verversing langs, en een
    // melding hertekent schermen.
    if (nieuw.length == _vanPc.length &&
        nieuw.entries.every((e) =>
            _vanPc[e.key]?.aantal == e.value.aantal &&
            _vanPc[e.key]?.laatstMs == e.value.laatstMs)) {
      return;
    }
    _vanPc
      ..clear()
      ..addAll(nieuw);
    _bewaarStraks();
    notifyListeners();
  }

  /// Wanneer elk nummer het laatst ergens opende (id → ms), zoals de pc het meegaf ([vanServerGeopend]) of de zonelijn
  /// het net meldde ([elders]), plus wat hier opende. Op de pc leeg: daar leest [geopendOp] de winkel.
  final Map<String, int> _geopend = {};

  /// `geopend` uit `/api/state` overnemen. Alleen op een client. Samengevoegd, niet vervangen: wat de zonelijn intussen
  /// meldde of hier opende, kan nieuwer zijn dan dit antwoord.
  void vanServerGeopend(Map<String, dynamic> geopend) {
    for (final e in geopend.entries) {
      final at = ((e.value is Map ? e.value['at'] : null) as num?)?.toInt() ?? 0;
      if (at > (_geopend[e.key] ?? 0)) _geopend[e.key] = at;
      _inRonde(e.key, at);
    }
    _bewaarStraks();
  }

  /// `ronde` en `overgeslagen` uit `/api/state` overnemen (`LanStateStore.rondeVoorToestellen`). Alleen op een client.
  /// Een pc die ze niet kent, geeft null: dan blijft wat er was.
  void vanServerRonde(Object? ronde, Object? overgeslagen) {
    if (ronde is Map) {
      final b = (ronde['begin'] as num?)?.toInt() ?? 0;
      final hier = _rondeBegin;
      if (b > 0 && (hier == null || b >= hier)) {
        _rondeBegin = b;
        _rondeAl
          ..clear()
          ..addAll([for (final x in (ronde['al'] as List? ?? const [])) '$x']);
        // Wat hier of elders opende en nog niet in dit antwoord zat.
        for (final e in _geopend.entries) {
          _inRonde(e.key, e.value);
        }
      } else if (hier != null && b > 0) {
        // Hier begon een nieuwe ronde die de pc niet kreeg (er was geen pc): nog eens. Een op wordt niet bewaard tot
        // later, dus zonder dit bleef elk ander toestel in de oude ronde.
        unawaited(_stuurRonde(hier).catchError((_) {}));
      }
    }
    if (overgeslagen is Map) {
      _overslaanCijfers.clear();
      overgeslagen.forEach((k, v) {
        if (v is num && v > 0) _overslaanCijfers['$k'] = v.toInt().clamp(0, 9).toInt();
      });
    }
    _bewaarStraks();
  }

  void _inRonde(String id, int at) {
    final b = _rondeBegin;
    if (b != null && at >= b) _rondeAl.add(kortId(id));
  }

  /// De zonelijn meldt dat [id] ergens anders opende.
  void elders(String id, int at) {
    if (id.isEmpty) return;
    if (at > (_geopend[id] ?? 0)) _geopend[id] = at;
    _inRonde(id, at);
    _bewaarStraks();
  }

  /// Was [t] deze ronde al aan de beurt, op een van je toestellen: geopend of beluisterd sinds het begin van de ronde.
  /// Null: geen ronde bekend, of een nummer zonder gedeeld id. Zie [kRondeEersteKeer].
  bool? alAanDeBeurt(Track t) {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return null;
    final w = winkel;
    if (w != null) return w.alAanDeBeurt(id);
    final b = _rondeBegin;
    if (b == null) return null;
    if (_rondeAl.contains(kortId(id)) || (_geopend[id] ?? 0) >= b) return true;
    return (standVan(t)?.laatstMs ?? 0) >= b;
  }

  /// Hoe zwaar overslaan nog weegt voor [t], als factor op de weging ([overslaanFactor]). 1 = niet overgeslagen.
  double overslaanFactorVan(Track t) {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return 1;
    final w = winkel;
    if (w != null) return overslaanFactor(w.overslaanDruk(id));
    final c = _overslaanCijfers[kortId(id)];
    return c == null ? 1 : overslaanFactor(drukUitCijfer(c));
  }

  /// [t] werd overgeslagen in een shuffle (`telAlsOvergeslagen` in player.dart): naar de pc, zodat het op elk toestel een
  /// tijd verder weg schuift. Hier meteen één keer meer. Stil bij een fout.
  Future<void> overgeslagen(Track t) async {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return;
    final k = kortId(id);
    try {
      await pasToe(
        [
          {'type': 'skipped', 'trackId': id, 'at': nu}
        ],
        vooruit: () => _overslaanCijfers[k] = ((_overslaanCijfers[k] ?? 0) + 2).clamp(0, 9).toInt(),
      );
    } catch (_) {/* geen pc: hier weet hij het tot de pc weer antwoordt */}
    _bewaarStraks();
  }

  /// Een lijst die alles is (de hele bibliotheek, of alles op dit toestel) was deze ronde al helemaal aan de beurt: een
  /// nieuwe ronde, vanaf nu. Stil bij een fout; [vanServerRonde] stuurt hem dan later nog eens.
  Future<void> nieuweRonde() async {
    try {
      await _stuurRonde(nu);
    } catch (_) {}
    _bewaarStraks();
  }

  Future<void> _stuurRonde(int begin) => pasToe(
        [
          {'type': 'ronde', 'begin': begin}
        ],
        vooruit: () {
          if (begin == _rondeBegin) return;
          _rondeBegin = begin;
          _rondeAl.clear();
          for (final e in _geopend.entries) {
            _inRonde(e.key, e.value);
          }
        },
      );

  /// Wanneer [t] het laatst op een van je toestellen opende (ms), of null. Zie `kSchudWeg` in schudvolgorde.dart.
  int? geopendOp(Track t) {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return null;
    final w = winkel;
    if (w != null) return (w.geopend[id]?['at'] as num?)?.toInt();
    return _geopend[id];
  }

  /// [t] opende hier — gehoord of overgeslagen, dat weet nog niemand. Naar de pc, zodat elke shuffle op elk toestel het
  /// drie dagen achteraan houdt (Saber, 31-10-2026). Telt niet als beluisterd: dat blijft [meld]. Stil bij een fout.
  Future<void> geopend(Track t) async {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return;
    final nu = this.nu;
    try {
      await pasToe(
        [
          {'type': 'opened', 'trackId': id, 'at': nu}
        ],
        vooruit: () {
          _geopend[id] = nu;
          _inRonde(id, nu);
        },
      );
    } catch (_) {
      // Geen pc: hier weet hij het toch (vooruit), en de volgende shuffle op dit toestel houdt er rekening mee.
    }
    _bewaarStraks();
  }

  /// Je koos zelf iets: [artiesten] van de rij, en [plek] die je aantikte (-1: een shuffle van de hele rij). Voor je smaak op
  /// de pc ([gekozenArtiest]); stil bij een fout, zoals elke telling hier.
  Future<void> zelfGekozen(List<String> artiesten, int plek) async {
    final wie = gekozenArtiest(artiesten, plek);
    if (wie == null) return;
    try {
      await pasToe([
        {'type': 'zelf', 'artiest': wie, 'at': nu}
      ]);
    } catch (_) {/* geen pc: dan telt deze ene keer niet */}
  }

  /// Bijsturen op "Jouw smaak": [soort] is `artiest` of `hoek`, [v] null zet het terug. False als de pc het niet aannam; het
  /// scherm zegt dat dan.
  Future<bool> zetSmaak(String soort, String naam, Sturing? v) async {
    if (isClient && duwOps == null) return false;
    try {
      await pasToe([
        {'type': 'smaak', 'soort': soort, 'naam': naam, 'v': v?.name ?? '', 'at': nu}
      ]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Wat er van dit nummer bekend is, of null als het nooit klonk.
  Speelstand? standVan(Track t) {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return null;
    final w = winkel;
    if (w != null) {
      final p = w.plays[id];
      return p == null ? null : Speelstand(aantal: p.count, laatstMs: p.lastPlayedMs);
    }
    final pc = _vanPc[id];
    // Klonk het hier zonder dat de pc het aannam ([_hierGehoord]): één keer meer, en zo recent.
    final hier = _hierGehoord[id];
    if (hier != null && hier > (pc?.laatstMs ?? 0)) return Speelstand(aantal: (pc?.aantal ?? 0) + 1, laatstMs: hier);
    return pc;
  }

  /// Dit nummer is beluisterd. Zie `schudvolgorde.dart` voor wat "beluisterd" betekent.
  ///
  /// Een stroom (radio, een torrent) heeft geen id in de bibliotheek en telt dus niet mee — daar
  /// valt ook niets aan te wegen, want het staat niet in je shuffle.
  Future<void> meld(Track t) async {
    final id = idVanPad?.call(t.path);
    if (id == null || id.isEmpty) return;
    final nu = this.nu;
    // Stil bij een fout, anders dan bij een hartje: dit is een telling die op de achtergrond
    // meeloopt, en een melding "kon niet tellen" over een nummer dat gewoon speelt is erger dan de
    // gemiste telling zelf. [pasToe] gooit met opzet, dus hier wordt hij opgevangen.
    try {
      await pasToe(
        [
          {'type': 'played', 'trackId': id, 'at': nu}
        ],
        // Meteen zelf ophogen, zodat je eigen luisterbeurt al meeweegt in de volgende trekking en niet
        // pas na de eerstvolgende verversing van de pc.
        vooruit: () {
          final was = _vanPc[id];
          _vanPc[id] = Speelstand(aantal: (was?.aantal ?? 0) + 1, laatstMs: nu);
        },
        terug: () {
          final was = _vanPc[id];
          if (was == null) return;
          if (was.aantal <= 1) {
            _vanPc.remove(id);
          } else {
            _vanPc[id] = Speelstand(aantal: was.aantal - 1, laatstMs: was.laatstMs);
          }
        },
      );
    } catch (_) {
      // De pc nam het niet aan; `terug` heeft de eigen telling al hersteld. Hier blijft het wel bewaard ([_hierGehoord]),
      // zodat een shuffle zonder pc weet dat je het net hoorde.
      if (isClient) {
        _hierGehoord[id] = nu;
        notifyListeners();
      }
    }
    _bewaarStraks();
  }
}
