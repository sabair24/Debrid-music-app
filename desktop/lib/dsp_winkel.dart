/// Speaker & Room DSP: wat dit toestel onthoudt (Saber, 07-12-2026). `dsp.json` in de appmap — bewust NIET in
/// [AppSettings], want die gaan mee naar het account en naar andere toestellen, en een profiel hoort bij een uitgang van
/// DIT toestel of bij een speaker die de pc aanstuurt.
///
/// - Profielen: de vier standaard (aanpasbaar, met "terug naar standaard") plus eigen.
/// - Per apparaat (uitgang van dit toestel of speaker, zie [uitgangSleutel]/[speakerSleutel]) welk profiel en welke
///   volumestand ([VolumeStand]).
/// - Eén Bypass voor alles: één tik en alles klinkt onbewerkt, om te vergelijken.
/// - Welke geluidsuitgang mpv op dit toestel gebruikt.
/// - Per Sonos de stand van bas/treble/loudness zoals hij was vóór de app eraan kwam ("terug naar hoe het was").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'dsp.dart';
import 'paths.dart';

typedef SonosKlank = ({int bas, int treble, bool loudness});

class DspWinkel extends ChangeNotifier {
  DspWinkel({File? bestand}) : _vast = bestand;

  /// De winkel van dit toestel. De pc-server en de speakerkant lezen hem hier (ze worden elders gemaakt dan main.dart).
  static DspWinkel? huidige;

  /// Op de pc: het adres van [pad] op zijn eigen server (127.0.0.1), of null als het geen nummer uit de bibliotheek is.
  /// Ingehangen door de server ([LanServer]); daarlangs speelt de pc een nummer met profiel, want de mpv van de app kan
  /// zelf geen EQ (gemeten 07-12-2026, zie dsp.dart).
  static String? Function(String pad)? lusAdres;

  /// Op de pc (main.dart): de speakers die hij kent, met hun soort (`sonos`, `kef`, `cast`, `upnp`, `shield`). Op een
  /// toestel null: speakerprofielen stel je in op de pc, die stuurt ze aan.
  static Future<List<({String id, String naam, String soort})>> Function()? speakers;

  /// Op de pc: bas/treble/loudness van een Sonos lezen en zetten (teruggelezen na het zetten).
  static Future<SonosKlank?> Function(String id)? sonosLees;
  static Future<SonosKlank?> Function(String id, {int? bas, int? treble, bool? loudness})? sonosZet;

  /// Op de pc: desk/wall mode van een KEF, alleen gelezen (de waarschuwing over dubbel corrigeren).
  static Future<({bool desk, double deskDb, bool wall, double wallDb})?> Function(String id)? kefLees;

  final File? _vast;
  File get _bestand => _vast ?? appFile('dsp.json');

  List<DspProfiel> _profielen = standaardProfielen();
  final Map<String, String> _koppeling = {};
  final Map<String, VolumeStand> _standen = {};
  final Map<String, SonosKlank> _sonosOrigineel = {};
  bool _bypass = false;
  String _uitgang = 'auto';
  Timer? _bewaarKlok;

  List<DspProfiel> get profielen => List.unmodifiable(_profielen);
  bool get bypass => _bypass;

  /// De mpv-geluidsuitgang van dit toestel (`auto` = de systeemuitgang).
  String get uitgang => _uitgang;
  String get uitgangNu => uitgangSleutel(_uitgang);

  DspProfiel? profiel(String id) {
    for (final p in _profielen) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Het profiel van een apparaat; niets gekozen = Pure (ook de Shield: Saber 07-12-2026, de Amp doet het werk).
  DspProfiel profielVoor(String sleutel) => profiel(_koppeling[sleutel] ?? kPuurId) ?? standaardProfielen().first;

  VolumeStand standVoor(String sleutel) => _standen[sleutel] ?? VolumeStand.normaal;

  /// De code voor de lijn ([eqCode]), of null als er niets bewerkt wordt: Bypass, bit-perfect, of een profiel dat niets
  /// doet. Null betekent: het origineel, onaangeroerd.
  String? codeVoor(String sleutel) {
    if (_bypass || standVoor(sleutel) == VolumeStand.bitPerfect) return null;
    final p = profielVoor(sleutel);
    return isPuur(p) ? null : eqCode(p);
  }

  /// [codeVoor] voor de uitgang die dit toestel nu gebruikt.
  String? get codeNu => codeVoor(uitgangNu);

  SonosKlank? sonosOrigineel(String sleutel) => _sonosOrigineel[sleutel];

  // ── Wijzigen ──────────────────────────────────────────────────────────────────────────────────────────────────────

  void zetBypass(bool aan) {
    if (aan == _bypass) return;
    _bypass = aan;
    _gewijzigd();
  }

  void koppel(String sleutel, String profielId) {
    if (profiel(profielId) == null || _koppeling[sleutel] == profielId) return;
    _koppeling[sleutel] = profielId;
    _gewijzigd();
  }

  void zetStand(String sleutel, VolumeStand stand) {
    if (standVoor(sleutel) == stand) return;
    if (stand == VolumeStand.normaal) {
      _standen.remove(sleutel);
    } else {
      _standen[sleutel] = stand;
    }
    _gewijzigd();
  }

  void zetUitgang(String mpvApparaat) {
    final u = mpvApparaat.isEmpty ? 'auto' : mpvApparaat;
    if (u == _uitgang) return;
    _uitgang = u;
    _gewijzigd();
  }

  /// Een profiel opslaan (bestaand id: vervangen, anders erbij).
  void bewaarProfiel(DspProfiel p) {
    final i = _profielen.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      if (_profielen[i] == p) return;
      _profielen = [..._profielen]..[i] = p;
    } else {
      _profielen = [..._profielen, p];
    }
    _gewijzigd();
  }

  /// Een nieuw profiel, als kopie van [van] (of leeg), met naam [naam]. Geeft het id terug.
  String nieuwProfiel(String naam, {DspProfiel? van}) {
    final id = 'eigen_${DateTime.now().microsecondsSinceEpoch}';
    final schoon = naam.trim().isEmpty ? 'Nieuw profiel' : naam.trim();
    bewaarProfiel(van == null
        ? DspProfiel(id: id, naam: schoon, banden: legeBanden())
        : van.kopie(id: id, naam: schoon));
    return id;
  }

  void hernoem(String id, String naam) {
    final p = profiel(id);
    if (p == null || naam.trim().isEmpty) return;
    bewaarProfiel(p.kopie(naam: naam.trim()));
  }

  /// Een eigen profiel weg. Apparaten die het gebruikten vallen terug op Pure. De vier standaard blijven altijd.
  void wis(String id) {
    if (kStandaardIds.contains(id) || profiel(id) == null) return;
    _profielen = [for (final p in _profielen) if (p.id != id) p];
    _koppeling.removeWhere((_, v) => v == id);
    _gewijzigd();
  }

  void terugNaarStandaard(String id) {
    final s = standaardVoor(id);
    if (s != null) bewaarProfiel(s);
  }

  /// Hoe deze Sonos stond vóór de app eraan kwam. Alleen de eerste keer: daarna is het de stand van de app.
  void onthoudSonosOrigineel(String sleutel, SonosKlank k) {
    if (_sonosOrigineel.containsKey(sleutel)) return;
    _sonosOrigineel[sleutel] = k;
    _gewijzigd();
  }

  void _gewijzigd() {
    notifyListeners();
    // Een schuif geeft tientallen stappen per seconde; bewaren als hij even stilstaat.
    _bewaarKlok?.cancel();
    _bewaarKlok = Timer(const Duration(milliseconds: 400), () => unawaited(bewaar()));
  }

  // ── Bestand ───────────────────────────────────────────────────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
        'versie': 1,
        'profielen': [for (final p in _profielen) p.toJson()],
        'koppeling': _koppeling,
        'standen': {for (final e in _standen.entries) e.key: e.value.name},
        'bypass': _bypass,
        'uitgang': _uitgang,
        'sonos': {
          for (final e in _sonosOrigineel.entries)
            e.key: {'bas': e.value.bas, 'treble': e.value.treble, 'loudness': e.value.loudness},
        },
      };

  void vanJson(Map<String, dynamic> m) {
    final gelezen = [for (final o in (m['profielen'] as List?) ?? const []) DspProfiel.vanJson(o)].whereType<DspProfiel>();
    final perId = <String, DspProfiel>{};
    for (final p in gelezen) {
      perId.putIfAbsent(p.id, () => p);
    }
    // De vier standaard altijd, vooraan en in hun volgorde; daarna de eigen.
    _profielen = [
      for (final s in standaardProfielen()) perId[s.id] ?? s,
      for (final p in perId.values) if (!kStandaardIds.contains(p.id)) p,
    ];
    _koppeling
      ..clear()
      ..addAll({
        for (final e in ((m['koppeling'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String && profiel(e.value as String) != null) e.key as String: e.value as String,
      });
    _standen
      ..clear()
      ..addAll({
        for (final e in ((m['standen'] as Map?) ?? const {}).entries)
          if (e.key is String)
            for (final s in VolumeStand.values)
              if (s.name == e.value && s != VolumeStand.normaal) e.key as String: s,
      });
    _bypass = (m['bypass'] as bool?) ?? false;
    _uitgang = ((m['uitgang'] as String?) ?? '').isEmpty ? 'auto' : m['uitgang'] as String;
    _sonosOrigineel
      ..clear()
      ..addAll({
        for (final e in ((m['sonos'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is Map)
            e.key as String: (
              bas: ((e.value as Map)['bas'] as num? ?? 0).toInt().clamp(-10, 10),
              treble: ((e.value as Map)['treble'] as num? ?? 0).toInt().clamp(-10, 10),
              loudness: ((e.value as Map)['loudness'] as bool?) ?? true,
            ),
      });
  }

  Future<void> laad() async {
    try {
      final f = _bestand;
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString());
        if (m is Map<String, dynamic>) vanJson(m);
      }
    } catch (e) {
      debugPrint('dsp.json niet gelezen: $e');
    }
    notifyListeners();
  }

  /// Via een tijdelijk bestand en een hernoeming, zoals elk staatsbestand van deze app.
  Future<void> bewaar() async {
    _bewaarKlok?.cancel();
    try {
      final f = _bestand;
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('dsp.json niet bewaard: $e');
    }
  }

  @override
  void dispose() {
    _bewaarKlok?.cancel();
    super.dispose();
  }
}
