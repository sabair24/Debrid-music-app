/// Wat het vergrendelscherm en de melding van de gsm tonen en bedienen (zones, stap 2.6).
///
/// **Wat Saber koos (21-10-2026).** "Wat de gsm zelf speelt gaat voor; pas als hij zelf niets speelt, de
/// gekozen zone." Kies je op je gsm de pc als zone en speelt de gsm zelf niets, dan staat op het
/// vergrendelscherm wat de pc speelt, met knoppen die de pc bedienen, en regelen de volumeknoppen het
/// volume van de app op de pc. Speelt de gsm zelf iets, dan gaat alles over de gsm, zoals altijd.
///
/// Alleen op Android: iOS toont op het vergrendelscherm alleen wat het toestel zelf laat klinken, en de
/// volumeknoppen gaan daar altijd naar het toestel.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'player.dart' show NowPlayingSource, RepeatMode;
import 'zone_speler.dart';

/// Welke van de twee het vergrendelscherm toont: dit toestel als het zelf speelt of als er geen zone op
/// afstand gekozen is, anders de gekozen zone. Met [lokaalVoor] uit altijd de gekozen zone, zoals de balk in de app.
bool volgAfstand({required bool lokaalSpeelt, required bool afstandGekozen, bool lokaalVoor = true}) =>
    afstandGekozen && !(lokaalVoor && lokaalSpeelt);

/// Het volume van wat het vergrendelscherm nu toont, als dat een zone op afstand is.
abstract interface class Afstandsvolume {
  /// Het volume van de app in die zone (0–100), of null: dan regelen de volumeknoppen het toestel zelf.
  int? get afstandsvolume;
  void zetAfstandsvolume(int v);
}

/// Het volume van wat je hoort, voor een widget: de gekozen zone, anders de speaker waar dit toestel naar speelt, en
/// anders dit toestel zelf ([hier]; null op de gsm, die regelt het zelf). Heeft wie speelt er geen, dan null: nooit het
/// volume van een ander toestel dan dat je hoort.
int? volumeDatJeHoort({
  required bool zoneGekozen,
  required int? zone,
  required bool cast,
  required int? speaker,
  required int? hier,
}) =>
    zoneGekozen
        ? zone
        : cast
            ? speaker
            : hier;

/// De stap van één druk op een volumeknop, voor een zone op afstand. Eén (Saber, 27-10-2026: "kan dit ook in 1 stap
/// per keer, en echt vloeiend en snel reactie wil ik"); was vijf. Ingedrukt houden herhaalt de knop.
const kVolumeStap = 1;

/// Volgt dit toestel of de gekozen zone, zie de uitleg bovenaan.
class Volgbron extends ChangeNotifier implements NowPlayingSource, Afstandsvolume {
  Volgbron(
      {required this.lokaal,
      required this.gekozen,
      this.lokaalVoor = true,
      bool Function()? opVoorgrond,
      int Function()? klok,
      this.adem = const Duration(seconds: 8)})
      : _opVoorgrond = opVoorgrond ?? (() => true),
        _klok = klok {
    lokaal.addListener(notifyListeners);
    gekozen.addListener(_zoneVeranderd);
    _onthoudNummer();
  }

  final NowPlayingSource lokaal;
  final GekozenZone gekozen;

  /// Zie [volgAfstand]. Uit voor de mini-speler op de pc: die toont hetzelfde als de balk van de app.
  final bool lokaalVoor;

  /// Staat de app nu voor (in beeld)? Zie [speeltErgens].
  final bool Function() _opVoorgrond;

  /// Zo lang na een wissel mag een zone nog laden voor "speelt niet" ook echt gestopt betekent. Zie [_wisselt].
  final Duration adem;
  final int Function()? _klok;
  int get _nu => _klok?.call() ?? DateTime.now().millisecondsSinceEpoch;

  /// De app kwam weer in beeld (of iets anders veranderde): opnieuw laten bekijken.
  void herbekijk() => notifyListeners();

  /// De zone op afstand die het vergrendelscherm nu toont, of null.
  ZoneSpeler? get opAfstand {
    final a = gekozen.opAfstand;
    return a != null && volgAfstand(lokaalSpeelt: lokaal.speeltErgens, afstandGekozen: true, lokaalVoor: lokaalVoor)
        ? a
        : null;
  }

  NowPlayingSource get _actief => opAfstand ?? lokaal;

  @override
  Track? get current => _actief.current;
  @override
  bool get playing => opAfstand == null ? lokaal.playing : speeltErgens;

  String? _nummer;
  int _nummerOp = 0;
  int? _stilOp;
  Timer? _ademKlok;

  void _onthoudNummer() {
    final pad = gekozen.opAfstand?.current?.path;
    if (pad == _nummer) return;
    _nummer = pad;
    _nummerOp = _nu;
  }

  void _zoneVeranderd() {
    _onthoudNummer();
    _ademKlok?.cancel();
    _ademKlok = null;
    final a = opAfstand;
    _stilOp = a == null || a.speeltErgens ? null : _stilOp ?? _nu;
    // Komt er na een wissel geen geluid meer, dan zegt niemand dat nog: zelf nog eens kijken.
    if (a != null && _getoondSpelend && !a.speeltErgens && _wisselt(a)) _ademKlok = Timer(adem, notifyListeners);
    notifyListeners();
  }

  /// Is de zone tussen twee nummers? Een tv of speaker meldt dan even "speelt niet", tot het volgende geladen is.
  ///
  /// **Waarom.** Gemeten op 28-12-2026 (S26 en Shield): op die ene melding liet de gsm bij elke wissel de mediadienst
  /// los. Uit de achtergrond mag hij hem daarna niet meer starten ([speeltErgens]), en een minuut later bevroor Android
  /// de app: het vergrendelscherm en de widget bleven staan op het nummer dat net begon.
  bool _wisselt(ZoneSpeler a) {
    if (_nu - _nummerOp < adem.inMilliseconds) return true;
    // Nog op het vorige nummer, maar het is uit. Was het het laatste van de lijst, dan komt er niets meer.
    if (_nu - (_stilOp ?? _nu) >= adem.inMilliseconds) return false;
    final duur = a.duurErgens;
    return duur > Duration.zero && duur - a.positieErgens < const Duration(seconds: 2);
  }

  /// Toonde het vergrendelscherm de zone als spelend? Dan draait de mediadienst op de voorgrond al.
  bool _getoondSpelend = false;

  /// Tot wanneer een druk van HIER telt als reden om de mediadienst te starten.
  int _eigenDrukTot = 0;

  /// Speelt wat het vergrendelscherm toont — met één grendel voor een zone op afstand.
  ///
  /// **Waarom.** "Speelt" laat audio_service de mediadienst op de voorgrond zetten
  /// (\`startForegroundService\`). Android 12 en later weigert dat als de app in de achtergrond zit,
  /// behalve vlak na een druk op een mediaknop. Begint de zone te spelen omdat een ANDER toestel op play
  /// drukte terwijl de gsm weggestoken is en zijn dienst stillag, dan zou dat een fout geven. Dan toont
  /// het vergrendelscherm de zone nog even als gepauzeerd — tot de app in beeld komt, of tot je hier zelf
  /// op een knop drukt. Draaide de dienst al (de zone speelde al), dan gewoon "speelt".
  @override
  bool get speeltErgens {
    final a = opAfstand;
    if (a == null) return lokaal.speeltErgens;
    if (!a.speeltErgens) {
      if (_getoondSpelend && _wisselt(a)) return true;
      _getoondSpelend = false;
      return false;
    }
    if (_getoondSpelend || _opVoorgrond() || _nu < _eigenDrukTot) {
      _getoondSpelend = true;
      return true;
    }
    return false;
  }

  void _eigenDruk() => _eigenDrukTot = _nu + 10000;

  /// Een knop op de widget: een druk van hier, die de mediadienst mag starten. Zo blijft de gsm de zone daarna volgen.
  void druk() {
    _eigenDruk();
    notifyListeners();
  }

  /// Speelt het echt, los van de mediadienst ([speeltErgens])? Voor de widget: die start er geen.
  bool get klinkt => (opAfstand ?? lokaal).speeltErgens;
  @override
  Duration get position => _actief.position;
  @override
  Duration get duration => _actief.duration;
  @override
  Uint8List? get currentCover => _actief.currentCover;
  @override
  void playPause() {
    // Tussen twee nummers staat er "speelt": dan is deze knop een pauze.
    if (opAfstand != null && speeltErgens) return pauzeer();
    _eigenDruk();
    _actief.playPause();
  }

  @override
  void speelAf() {
    _eigenDruk();
    _actief.speelAf();
  }

  @override
  void pauzeer() {
    _getoondSpelend = false;
    _actief.pauzeer();
  }

  @override
  Duration get positieErgens => _actief.positieErgens;
  @override
  Duration get duurErgens => _actief.duurErgens;
  @override
  Future<void> next() => _actief.next();
  @override
  Future<void> prev() => _actief.prev();
  @override
  void seek(Duration d) => _actief.seek(d);
  @override
  bool get shuffle => _actief.shuffle;
  @override
  RepeatMode get repeat => _actief.repeat;
  @override
  void zetShuffle(bool aan) => _actief.zetShuffle(aan);
  @override
  void zetHerhaal(RepeatMode m) => _actief.zetHerhaal(m);

  /// Een navigatiestem of een telefoontje gaat over wat HIER klinkt, nooit over de Sonos in de kamer.
  @override
  void zetDemping(bool aan) => lokaal.zetDemping(aan);

  @override
  int? get afstandsvolume {
    final a = opAfstand;
    return a != null && a.heeftVolume ? a.volume.round() : null;
  }

  @override
  void zetAfstandsvolume(int v) => opAfstand?.setVolume(v.clamp(0, 100).toDouble());

  @override
  void dispose() {
    _ademKlok?.cancel();
    lokaal.removeListener(notifyListeners);
    gekozen.removeListener(_zoneVeranderd);
    super.dispose();
  }
}
