/// Licht zijn als niemand kijkt.
///
/// **Waarom.** Saber, 20-12-2026: "is het zo dat als enkel de (server) draait het heel licht is voor de pc?" Gemeten: de
/// processor wel (~0,2 %), het geheugen niet (1,6 GB). Daarvan is het meeste voor het scherm: gedecodeerde hoezen
/// (~500 MB) en de onzichtbare browser voor RuTracker (zes processen, ~290 MB). De server heeft geen van beide nodig.
library;

import 'dart:async';

/// Zo lang moet het venster weg zijn voor er iets vrijkomt: wie even minimaliseert, wil bij het terugkomen zijn hoezen.
const kRustNa = Duration(seconds: 60);

/// Zo lang blijft de onzichtbare RuTracker-browser open zonder vraag. Hij opent zichzelf weer als hij nodig is.
const kBrowserDichtNa = Duration(minutes: 10);

/// Geeft één keer vrij als het venster [na] lang weg is. Komt het eerder terug, dan gebeurt er niets.
class Achtergrondrust {
  Achtergrondrust(this.geefVrij, {this.na = kRustNa});
  final Future<void> Function() geefVrij;
  final Duration na;
  Timer? _klok;

  /// Het venster is weg (verborgen of klein in de taakbalk).
  void weg() => _klok ??= Timer(na, () => unawaited(geefVrij()));

  /// Het venster is er weer.
  void terug() {
    _klok?.cancel();
    _klok = null;
  }
}

/// Roept [bij] aan als er [na] lang niets gevraagd is, en nooit terwijl er nog iets loopt.
class Rustklok {
  Rustklok(this.na, this.bij);
  final Duration na;
  final Future<void> Function() bij;
  int _bezig = 0;
  Timer? _klok;

  Future<T> tijdens<T>(Future<T> Function() werk) async {
    _bezig++;
    _klok?.cancel();
    try {
      return await werk();
    } finally {
      if (--_bezig == 0) _klok = Timer(na, () => unawaited(bij()));
    }
  }

  void stop() => _klok?.cancel();
}
