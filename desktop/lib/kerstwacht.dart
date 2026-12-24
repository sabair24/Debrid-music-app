/// De wachter op de pc die kerstnummers naar je kerstverzameling brengt, waar ze ook landen (Saber, 16-12-2026: "als
/// het kerst is altijd naar kerst ongeacht, wat dit wil ik niet horen in de zomer haha"). Wat een kerstnummer is:
/// kerst.dart.
///
/// Een gedownload nummer, een gehouden radionummer, een heel album, een voorstel van Claude: elk had zijn eigen plek om
/// iets neer te zetten. In plaats van elk van die wegen kijkt hier één ronde naar het resultaat. Een verzameling staat
/// buiten je albums, je shuffle en je radio (verzameling.dart), dus daarmee is het ook uit de zomer.
///
/// En wat voor een AI-lijst met een eigen verzameling binnenkwam ([uitLijsten]; Saber, 24-12-2026: "vermeng de
/// kerstliedjes niet in men bibliotheek"), naar die verzameling. Dat wacht niet op het overzicht van de radio die het
/// haalde: het staat in je lijst, dus het blijft.
///
/// **Eén keer per nummer.** Wat in de kerstverzameling staat of gestaan heeft, staat in [bestand]. Zet je het daarna
/// zelf terug in je bibliotheek of in een andere verzameling, dan blijft het daar: de wachter begint er niet opnieuw
/// over.
///
/// **Nooit onder iets vandaan.** Een vers bestand krijgt [kKerstRust] (er wordt dan nog aan getagd, en een betere
/// versie kan nog landen), en wat [nogNiet] zegt — het speelt of komt zo ([kKerstVooruit]), het is op proef bij een
/// radio — wacht op een volgende ronde. Wat verderop in een rij staat, verhuist wel: de rij volgt het
/// (`LibraryStore.trackByPath`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'kerst.dart';
import 'models.dart';

/// Hoe lang een bestand stil moet liggen voor het verhuist.
const Duration kKerstRust = Duration(minutes: 10);

/// Hoe vaak de wachter kijkt, en hoe lang na het opstarten voor het eerst.
const Duration kKerstElke = Duration(minutes: 5);
const Duration kKerstStart = Duration(minutes: 3);

/// Zoveel nummers na het spelende blijven liggen: die opent een speler misschien net terwijl het bestand verhuist.
const int kKerstVooruit = 10;

/// Een nummer van een AI-lijst ligt korter stil: het hoeft niet eerst herkend te worden.
const Duration kLijstRust = Duration(minutes: 2);

/// Lukte het niet (het bestand stond open), dan pas na zoveel opnieuw.
const Duration kKerstOpnieuw = Duration(minutes: 30);

class Kerstwacht {
  Kerstwacht({
    required this.nummers,
    required this.idVan,
    required this.verzamelingen,
    required this.verhuis,
    required this.nogNiet,
    this.uitLijsten,
    this.inGebruik,
    this.bezig,
    this.bestand,
    this.log,
    DateTime Function()? klok,
  }) : _klok = klok ?? DateTime.now;

  /// Alles in de bibliotheek, ook wat in een verzameling staat.
  final Iterable<Track> Function() nummers;

  /// Het gedeelde id: dat blijft hetzelfde bij een verhuizing, het pad niet.
  final String? Function(Track t) idVan;

  /// De namen van de verzamelingen die er zijn.
  final Iterable<String> Function() verzamelingen;

  /// Bestanden naar een verzameling brengen ([LibraryStore.naarVerzameling]).
  final Future<({int verhuisd, int bezet})> Function(List<String> paden, String naam) verhuis;

  /// Moet dit nummer nog even blijven liggen?
  final bool Function(Track t) nogNiet;

  /// Per verzameling wat er voor een AI-lijst binnenkwam (`gelandVoorLijsten`), ook wat er al staat.
  final Map<String, List<Track>> Function()? uitLijsten;

  /// Speelt dit nummer, of komt het zo? Voor [uitLijsten], waar op proef bij een radio niet telt.
  final bool Function(Track t)? inGebruik;

  /// Leest de bibliotheek nu de schijf? Dan een ronde later.
  final bool Function()? bezig;

  /// Wat al eens in de kerstverzameling stond. Null: niet bewaren.
  final File? bestand;
  final void Function(String regel)? log;
  final DateTime Function() _klok;

  final Set<String> _gezien = {};
  final Map<String, DateTime> _geprobeerd = {};
  final Expando<bool> _oordeel = Expando('kerst');
  bool _geladen = false;
  bool _loopt = false;
  Timer? _timer;

  void start() {
    _timer ??= Timer(kKerstStart, () {
      unawaited(kijk());
      _timer = Timer.periodic(kKerstElke, (_) => unawaited(kijk()));
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Een nummer houdt zijn object zolang er niets aan verandert: dan hoeft de titel niet elke ronde opnieuw gelezen.
  bool _isKerst(Track t) => _oordeel[t] ??= isKerstnummer(t.title, album: t.album, genre: t.genre);

  /// Eén ronde. Geeft terug hoeveel er verhuisde.
  Future<int> kijk() async {
    if (_loopt || (bezig?.call() ?? false)) return 0;
    _loopt = true;
    try {
      if (!await _laad()) return 0;
      final uitLijst = await _naarLijsten();
      // De eerste keer alle titels, in brokken: 2422 stuks in één keer is een zichtbare hik.
      for (final (i, t) in [...nummers()].indexed) {
        _isKerst(t);
        if (i % 100 == 99) await Future<void>.delayed(Duration.zero);
      }
      final nu = _klok();
      final weg = <String, Track>{};
      var nieuw = false;
      for (final t in nummers()) {
        if (!_isKerst(t)) continue;
        final id = idVan(t);
        if (id == null) continue;
        if (isKerstVerzameling(t.verzameling)) {
          if (_gezien.add(id)) nieuw = true;
          continue;
        }
        if (_gezien.contains(id)) continue; // zelf teruggezet
        if (nu.difference(DateTime.fromMillisecondsSinceEpoch(t.addedMs)).abs() < kKerstRust) continue;
        final eerder = _geprobeerd[id];
        if (eerder != null && nu.difference(eerder) < kKerstOpnieuw) continue;
        if (nogNiet(t)) continue;
        weg[id] = t;
      }
      var verhuisd = 0;
      if (weg.isNotEmpty) {
        final naam = kerstVerzamelingUit(verzamelingen());
        for (final id in weg.keys) {
          _geprobeerd[id] = nu;
        }
        final r = await verhuis([for (final t in weg.values) t.path], naam);
        verhuisd = r.verhuisd;
        for (final t in nummers()) {
          final id = idVan(t);
          if (id == null || !weg.containsKey(id) || !isKerstVerzameling(t.verzameling)) continue;
          _geprobeerd.remove(id);
          if (_gezien.add(id)) nieuw = true;
        }
        log?.call('kerst: ${r.verhuisd} naar "$naam"${r.bezet == 0 ? '' : ', ${r.bezet} nog in gebruik'} — '
            '${weg.values.map((t) => '${t.artist} – ${t.title}').join('; ')}');
      }
      if (nieuw) await _bewaar();
      return verhuisd + uitLijst;
    } catch (e) {
      log?.call('kerst: ronde mislukt: $e');
      return 0;
    } finally {
      _loopt = false;
    }
  }

  /// Wat voor een AI-lijst binnenkwam, naar de verzameling van die lijst.
  Future<int> _naarLijsten() async {
    final nu = _klok();
    var verhuisd = 0;
    var nieuw = false;
    for (final e in (uitLijsten?.call() ?? const <String, List<Track>>{}).entries) {
      final weg = <String, Track>{};
      for (final t in e.value) {
        final id = idVan(t);
        if (id == null) continue;
        if (t.verzameling != null) {
          if (_gezien.add(id)) nieuw = true;
          continue;
        }
        if (_gezien.contains(id)) continue; // zelf teruggezet
        if (nu.difference(DateTime.fromMillisecondsSinceEpoch(t.addedMs)).abs() < kLijstRust) continue;
        final eerder = _geprobeerd[id];
        if (eerder != null && nu.difference(eerder) < kKerstOpnieuw) continue;
        if (inGebruik?.call(t) ?? false) continue;
        weg[id] = t;
      }
      if (weg.isEmpty) continue;
      for (final id in weg.keys) {
        _geprobeerd[id] = nu;
      }
      final r = await verhuis([for (final t in weg.values) t.path], e.key);
      verhuisd += r.verhuisd;
      for (final t in nummers()) {
        final id = idVan(t);
        if (id == null || !weg.containsKey(id) || t.verzameling == null) continue;
        _geprobeerd.remove(id);
        if (_gezien.add(id)) nieuw = true;
      }
      log?.call('ai-lijst: ${r.verhuisd} naar "${e.key}"${r.bezet == 0 ? '' : ', ${r.bezet} nog in gebruik'} — '
          '${weg.values.map((t) => '${t.artist} – ${t.title}').join('; ')}');
    }
    if (nieuw) await _bewaar();
    return verhuisd;
  }

  /// Wat er al stond. Een bestand dat er is maar niet te lezen valt, is geen leeg geheugen: dan deze ronde niets doen,
  /// anders ging wat je zelf terugzette alsnog weer weg.
  Future<bool> _laad() async {
    if (_geladen) return true;
    final f = bestand;
    if (f != null && await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString());
        _gezien.addAll([for (final x in (j as Map)['gezien'] as List) '$x']);
      } catch (e) {
        log?.call('kerst: ${f.path} is niet te lezen ($e) — er verhuist nu niets');
        return false;
      }
    }
    return _geladen = true;
  }

  Future<void> _bewaar() async {
    final f = bestand;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({'gezien': [..._gezien]..sort()}), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      log?.call('kerst: kon ${f.path} niet bewaren: $e');
    }
  }
}
