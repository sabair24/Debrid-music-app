/// De echtheidsveger: meet op de pc elke FLAC één keer volledig door ([Echtheidsmeter]), en daarna
/// alleen wat er nieuw binnenkomt.
///
/// **Waarom een veger en niet de knop alleen** (20-10-2026). De volle meting vervangt de oude (drie
/// grepen van vier seconden), en wat die oude zei wordt bij het laden weggegooid ([echtheidsVersie]):
/// ~180 van zijn antwoorden waren fout. Zonder veger stond er na het bijwerken geen enkele badge meer tot
/// iemand op "meten" drukte. Nu meet de pc de bibliotheek in de achtergrond opnieuw — ~1 s per nummer,
/// één tegelijk, op de harde schijf achter elkaar — en vult de badges en de Kwaliteit-lijst vanzelf.
///
/// Zelfde gedrag als de luidheidsveger ([LuidheidVeger]): pas na een paar minuten, wachten zolang de
/// bibliotheek scant, de pc omzet of de luidheidsveger meet, en een lopende meting loslaten als een
/// bestand gewist of verplaatst wordt (Windows houdt een bestand vast zolang ffmpeg het open heeft).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'echtheid.dart';
import 'echtheid_meter.dart';
import 'echtheid_oordelen.dart';
import 'integriteit.dart';
import 'audioformaten.dart' show isVerliesvrij;
import 'kopiesoort.dart' show studioTegengesproken, vinylTegengesproken;
import 'lan/transcode.dart' show Transcoder;
import 'library.dart';
import 'models.dart';
import 'warm_log.dart';

class EchtheidVeger {
  EchtheidVeger({
    required this.library,
    this.enabled = true,
    Echtheidsmeter? meter,
    this.bezigElders,
    this.startNa = const Duration(minutes: 6),
    this.rust = const Duration(seconds: 30),
    this.tussenpoos = const Duration(milliseconds: 300),
  }) : _meter = meter ?? Echtheidsmeter(cacheMap: '${library.configDir}${Platform.pathSeparator}echtheid');

  final LibraryStore library;
  final bool enabled;
  final bool Function()? bezigElders;
  final Duration startNa, rust, tussenpoos;
  final Echtheidsmeter _meter;

  /// Voor de hartslag: wat de veger nu doet.
  static final ValueNotifier<String> voortgang = ValueNotifier<String>('');

  late final WarmLog _log = WarmLog('${library.configDir}${Platform.pathSeparator}echtheid.log');

  bool _gestart = false, _gestopt = false, _bezig = false, _nogEens = false;
  bool get bezig => _bezig;
  Timer? _start, _herstart;
  int? _pid;
  String? _pidPad;
  final Map<String, DateTime> _geblokkeerd = {};

  /// Wat deze sessie al gemeten werd en niet te beoordelen was (geen meetbare audio, een meting die niets
  /// opleverde). Niet onthouden in het oordelenbestand — een volgende versie kan het misschien wel — maar
  /// ook niet elke ronde opnieuw: gemeten op 20-10-2026 maten twee zulke bestanden zich elke 30 s opnieuw,
  /// want het verversen na een ronde telt als "bibliotheek veranderd" en start de volgende.
  final Set<String> _onbeoordeelbaar = {};

  Future<void> start() async {
    if (!enabled || library.isRemote || _gestart || !_meter.available) return;
    _gestart = true;
    library.addListener(_veranderd);
    _start = Timer(startNa, () => unawaited(ronde()));
  }

  void stop() {
    _gestopt = true;
    _start?.cancel();
    _herstart?.cancel();
    library.removeListener(_veranderd);
    final pid = _pid;
    if (pid != null) Process.killPid(pid);
  }

  void _veranderd() {
    if (_gestopt || !_gestart || (_start?.isActive ?? false)) return;
    _herstart?.cancel();
    _herstart = Timer(rust, () => unawaited(ronde()));
  }

  /// Breek een lopende meting op [paden] af en laat die paden ~10 s met rust.
  Future<void> laatLos(List<String> paden) async {
    final tot = DateTime.now().add(const Duration(seconds: 10));
    final weg = {for (final p in paden) p.toLowerCase()};
    for (final p in weg) {
      _geblokkeerd[p] = tot;
    }
    final pid = _pid, pad = _pidPad;
    if (pid != null && pad != null && weg.contains(pad.toLowerCase())) {
      Process.killPid(pid);
      // Even wachten tot Windows het bestand loslaat.
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  bool _isGeblokkeerd(String pad) {
    final tot = _geblokkeerd[pad.toLowerCase()];
    return tot != null && DateTime.now().isBefore(tot);
  }

  Future<bool> _wachtOpRust() async {
    while (!_gestopt && (library.scanning || (bezigElders?.call() ?? false) || Transcoder.bezig)) {
      voortgang.value = library.scanning ? 'echtheid wacht: bibliotheek scant' : 'echtheid wacht';
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return !_gestopt;
  }

  /// Nog te meten: nooit gemeten, een 48 kHz-bestand zonder spiegeltest ([Echtheidsoordeel.mistSpiegel]), een bestand van
  /// meer dan 24 bits dat zijn diepte nog niet per seconde mat ([Echtheidsoordeel.mistKern]), of een oordeel van vóór de
  /// strenge meting van 01-12-2026 ([Echtheidsoordeel.mistStreng]).
  bool _moetMeten(Track t) {
    final o = gemeten(t.path);
    return o == null || _mistIets(o, t);
  }

  bool _mistIets(Echtheidsoordeel o, Track t) =>
      o.mistSpiegel(t.sampleRate) || o.mistKern(t.bitsPerSample) || o.mistStreng;

  /// Meet de veger dit bestand? Elke FLAC, en sinds 01-12-2026 ook de andere verliesvrije formaten — WavPack, APE, AIFF,
  /// WAV … (Saber, na de strenge scan: "WavPack, APE, AIFF en m4a ook meten"; een opgeschaalde "Earth Song" in WavPack
  /// was nooit gemeten). Geen DSD (1 bit: geen PCM om te meten), en geen m4a: dat kan net zo goed AAC zijn.
  @visibleForTesting
  static bool meetbaar(Track t) => t.isFlac || (isVerliesvrij(t.ext) && t.bitsPerSample >= 8);

  /// Een studioversie die de spiegeltest als opgeschaald betrapte: de pc gooit hem weg (prullenbak), het nummer blijft.
  /// Saber, 25-11-2026, na Chris Isaak "Blue Hotel": "Weggooien + app leert het" — en 28-10-2026: "Ik wil geen fake enkel
  /// echt". Gezet in main.dart; null in een toets.
  Future<void> Function(Track versie, Echtheidsoordeel o)? bijGespiegeldeVersie;

  /// Een ander bestand dat de meter als studio tegenspreekt ([studioTegengesproken]): nep, of een muur rond 20 kHz — of
  /// als plaat ([vinylTegengesproken]): een mp3-klif waar een plaat ruist. Of het een versie is en weg mag, beslist
  /// main.dart (`nepStudioVersieWeg`, `vinylTegengesproken`). Saber, 26-11-2026, na Ricky Martin "Maria": "ik wil geen nep
  /// in de app". Null in een toets.
  Future<void> Function(Track versie, Echtheidsoordeel o)? bijTegengesprokenStudio;

  /// De nog ongemeten verliesvrije bestanden ([meetbaar]) — ook de versies (studio, cd, vinyl naast het nummer) —,
  /// nieuwste eerst: wat er net binnenkwam, wil je het eerst weten.
  List<Track> _teMeten() => [
        for (final t in library.metVersies)
          if (meetbaar(t) &&
              t.path.isNotEmpty &&
              _moetMeten(t) &&
              !_isGeblokkeerd(t.path) &&
              !_onbeoordeelbaar.contains(t.path.toLowerCase()))
            t,
      ]..sort((a, b) => b.addedMs.compareTo(a.addedMs));

  Future<void> ronde() async {
    if (_gestopt) return;
    if (_bezig) {
      _nogEens = true;
      return;
    }
    _bezig = true;
    try {
      await laadEchtheid();
      var lijst = _teMeten();
      if (lijst.isEmpty) return;
      final start = DateTime.now();
      _log.line('ronde: ${lijst.length} te meten');
      var gedaan = 0, nep = 0, kapot = 0, vermoedelijk = 0, niets = 0;
      while (lijst.isNotEmpty && !_gestopt) {
        final t = lijst.removeAt(0);
        if (!await _wachtOpRust()) break;
        if (!_moetMeten(t) || _isGeblokkeerd(t.path) || !File(t.path).existsSync()) continue;
        voortgang.value = 'echtheid ${gedaan + 1}/${gedaan + lijst.length + 1}';
        final oud = gemeten(t.path);
        final vers = moetVersGemeten(t.path) || (oud != null && _mistIets(oud, t));
        final gemetenNu = await _meter.van(t.path,
            gebruikCache: !vers,
            kopSampleRate: t.sampleRate,
            kopBits: t.bitsPerSample,
            duurSeconden: (t.duration?.inSeconds ?? 0).toDouble(), opStart: (pid) {
          _pid = pid;
          _pidPad = t.path;
        });
        _pid = null;
        _pidPad = null;
        if (vers) versGemeten(t.path);
        // Het bewijs van een andere kopie ([Echtheidsoordeel.bewijs]) gaat niet verloren door opnieuw te meten.
        final o = gemetenNu == null ? null : behoudBewijs(gemetenNu, oud);
        gedaan++;
        if (o == null || o.isOnbekend) {
          niets++;
          _onbeoordeelbaar.add(t.path.toLowerCase());
        } else {
          await onthoudOordeel(t.path, o);
          if (o.isNep) nep++;
          if (o.gespiegeld) {
            _log.line('OPGESCHAALD (spiegel ${o.spiegel!.toStringAsFixed(2)}): ${t.path}');
            final weg = bijGespiegeldeVersie;
            if (weg != null) await weg(t, o);
          } else if (studioTegengesproken(o) || vinylTegengesproken(o)) {
            final weg = bijTegengesprokenStudio;
            if (weg != null) await weg(t, o);
          }
          if (o.isVermoedelijk) vermoedelijk++;
          if (o.integriteit == Integriteit.fout) {
            kapot++;
            await onthoudHeelheid(t.path, (heel: false, reden: 'de controlesom van de samples klopt niet'));
            _log.line('KAPOT: ${t.path}');
          } else if (o.integriteit == Integriteit.klopt) {
            await onthoudHeelheid(t.path, (heel: true, reden: null));
          }
        }
        if (gedaan % 25 == 0) library.refreshFromCorrections();
        await Future<void>.delayed(tussenpoos);
      }
      // Alleen als er iets te tonen is: verversen meldt een verandering, en die start de volgende ronde.
      if (gedaan > niets) library.refreshFromCorrections();
      final s = DateTime.now().difference(start).inSeconds;
      _log.line('klaar: $gedaan gemeten in $s s — $nep nep, $vermoedelijk vermoedelijk, $kapot kapot, $niets niet te beoordelen'
          '${Echtheidsmeter.laatsteFout == null ? '' : ' (laatste fout: ${Echtheidsmeter.laatsteFout})'}');
    } catch (e) {
      _log.line('ronde MISLUKT: $e');
    } finally {
      _bezig = false;
      voortgang.value = '';
      if (_nogEens && !_gestopt) {
        _nogEens = false;
        unawaited(ronde());
      }
    }
  }
}
