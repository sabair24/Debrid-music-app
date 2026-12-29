/// Is wat jij hebt dezelfde opname als wat hier staat — of alleen dezelfde titel?
///
/// Saber, 29-12-2026: *"maria van ricky martin bestaat in het engels en spaans e, hoe onderscheiden we dit ?"* Deezer
/// kent
/// twee opnames die allebei "María" heten: 4:30 (half Engels, half Spaans) en 4:23 (Spaans). Aan de titel is niets te
/// zien,
/// en zoeken en de albumpagina noemden ze allebei "heb je al". Zijn keuze: bij dezelfde titel maar een andere lengte
/// luistert de app — het fragment van 30 seconden van de catalogus tegen jouw bestand ([Versiecontrole],
/// versiecontrole.dart).
///
/// Alleen bij een andere lengte: gelijke lengte en gelijke titel is dezelfde opname, zoals altijd. En pas als bewezen
/// is dat
/// het een andere is, heet het niet meer "heb je al": geen net, geen fragment of geen oordeel verandert niets.
///
/// Dat een kortere of langere kopie dezelfde opname is (een single tegen de albumversie), hoort de app zo ook.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'organize.dart' show trackIdentity;
import 'versiecontrole.dart' show kAndereVersieOnder;

enum OpnameOordeel { zelfde, anders }

/// Uit de overeenkomst van het fragment met het bestand. Onder [kAndereVersieOnder] (geijkt op zijn bibliotheek: een
/// andere
/// opname haalt 0,53–0,72) is het een andere; daarboven, ook bij twijfel, dezelfde.
OpnameOordeel? opnameOordeelUit(double? score) =>
    score == null ? null : (score < kAndereVersieOnder ? OpnameOordeel.anders : OpnameOordeel.zelfde);

/// Luisteren op de pc: [kopieen] zijn het nummer en zijn versies. Nooit naar een vinylkopie: een plaat klinkt soms zo
/// anders
/// dat dezelfde opname maar 0,72 haalt (Nightvision, 25-10-2026). Heb je alleen vinyl, dan is er geen oordeel.
Future<OpnameOordeel?> luisterNaarOpname(
  List<({String pad, bool vinyl})> kopieen,
  Future<double?> Function(String pad, {required String artiest, required String titel, int? seconden}) score,
  String artiest,
  String titel,
  int seconden,
) async {
  final k = kopieen.where((x) => !x.vinyl).firstOrNull;
  if (k == null) return null;
  return opnameOordeelUit(await score(k.pad, artiest: artiest, titel: titel, seconden: seconden));
}

/// Onthoudt wat er geluisterd is, en luistert één voor één naar wat nog niet bekend is.
class Opnamevergelijker extends ChangeNotifier {
  Opnamevergelijker({
    required this.luister,
    this.bestand,
    this.opnieuwNa = const Duration(hours: 1),
    DateTime Function()? nu,
  }) : _nu = nu ?? DateTime.now;

  /// Op de pc: [luisterNaarOpname]. Op een toestel: de pc vragen, want daar staan de bestanden. Null: geen oordeel.
  final Future<OpnameOordeel?> Function(Track eigen, String artiest, String titel, int seconden) luister;

  /// Waar het bewaard wordt, of null (een toets).
  final String? bestand;

  final Map<String, OpnameOordeel> _oordelen = {};

  /// Leverde een vraag niets op (geen net, geen fragment), dan pas na zo lang opnieuw: niet bij elke herbouw van een
  /// scherm. Een toestel vraagt het sneller, want daar is "niets" meestal een pc die even niet antwoordde.
  final Duration opnieuwNa;
  final DateTime Function() _nu;

  /// Wanneer iets het laatst gevraagd werd.
  final Map<String, DateTime> _gevraagd = {};
  Future<void> _rij = Future.value();
  int _wachtend = 0;

  bool get bezig => _wachtend > 0;

  /// Tot alles wat nu gevraagd is, beluisterd is.
  Future<void> klaar() => _rij;

  /// De eigen lengte hoort erbij: vervang je het nummer door een andere opname, dan begint het opnieuw.
  static String _sleutel(Track eigen, String artiest, String titel, int seconden) =>
      '${trackIdentity(artiest, titel)}|${eigen.duration?.inSeconds ?? 0}|$seconden';

  Future<void> laad() async {
    try {
      final p = bestand;
      if (p == null || !await File(p).exists()) return;
      final j = jsonDecode(await File(p).readAsString());
      if (j is! Map) return;
      for (final e in j.entries) {
        final o = OpnameOordeel.values.where((x) => x.name == e.value).firstOrNull;
        if (o != null) _oordelen['${e.key}'] = o;
      }
    } catch (_) {
      /* dan wordt er opnieuw geluisterd */
    }
  }

  /// Is [eigen] dezelfde opname als [titel] van [artiest], [seconden] lang? Null: nog niet beluisterd — dat gebeurt nu
  /// op de
  /// achtergrond, en [notifyListeners] zegt wanneer het bekend is.
  OpnameOordeel? oordeel(Track eigen, String artiest, String titel, int seconden) {
    final k = _sleutel(eigen, artiest, titel, seconden);
    final al = _oordelen[k];
    if (al != null) return al;
    final vorige = _gevraagd[k];
    if (vorige != null && _nu().difference(vorige).abs() < opnieuwNa) return null;
    _gevraagd[k] = _nu();
    _wachtend++;
    _rij = _rij.then((_) async {
      try {
        final o = await luister(eigen, artiest, titel, seconden);
        if (o != null) {
          _oordelen[k] = o;
          await _bewaar();
          notifyListeners();
        }
      } catch (_) {
        /* geen net: later opnieuw, tot dan blijft het "heb je al" */
      } finally {
        _wachtend--;
      }
    });
    return null;
  }

  /// Zoals [oordeel], maar wachten tot er geluisterd is: voor een toestel dat het aan de pc vraagt.
  Future<OpnameOordeel?> wacht(Track eigen, String artiest, String titel, int seconden) async {
    final al = oordeel(eigen, artiest, titel, seconden);
    if (al != null) return al;
    await klaar();
    return _oordelen[_sleutel(eigen, artiest, titel, seconden)];
  }

  Future<void> _bewaar() async {
    final p = bestand;
    if (p == null) return;
    try {
      final tmp = File('$p.tmp');
      await tmp.writeAsString(jsonEncode({for (final e in _oordelen.entries) e.key: e.value.name}));
      await tmp.rename(p);
    } catch (_) {
      /* volgende keer opnieuw */
    }
  }
}
