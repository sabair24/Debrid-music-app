/// Wachten tot een nummer dat gehaald wordt in je bibliotheek staat, en dan één keer iets doen: spelen, in de rij, in
/// een lijst (bediening.dart).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Zo lang blijft een opdracht wachten. Daarna staat het nummer, als het nog komt, gewoon in je bibliotheek: muziek die
/// een uur later ineens begint, wil niemand.
const Duration kWachtOpLanding = Duration(minutes: 20);

/// Roept [dan] één keer aan zodra [kijk] een nummer geeft; kijkt telkens als [bij] verandert. Stopt als [nodig] onwaar
/// wordt (je drukte op Stop) of na [hoelang]. Geeft terug hoe je er zelf mee stopt.
VoidCallback wachtOpLanding({
  required Listenable bij,
  required Track? Function() kijk,
  required void Function(Track t) dan,
  required bool Function() nodig,
  Duration hoelang = kWachtOpLanding,
}) {
  var klaar = false;
  late final Timer klok;
  late final VoidCallback luister;
  void stop() {
    if (klaar) return;
    klaar = true;
    klok.cancel();
    bij.removeListener(luister);
  }

  luister = () {
    if (klaar) return;
    if (!nodig()) return stop();
    final t = kijk();
    if (t == null) return;
    stop();
    dan(t);
  };
  klok = Timer(hoelang, stop);
  bij.addListener(luister);
  return stop;
}

/// Is [t] het nummer dat net binnenkwam, en niet iets wat je al had? [ids]: wat er vóór de opdracht stond, op het
/// gedeelde id (een pad verandert als je van wifi naar 5G gaat). [seconden]: de lengte van wat gehaald wordt, met
/// [marge] speling; 0 = onbekend.
///
/// Streng, want wat hier waar op zegt komt op proef te staan (`RadioBesturing.neemOpProef`), en dat mag nooit je eigen
/// muziek zijn. Zonder id of zonder bekende lengte van het bestand: nee.
bool isNieuwGeland(Track t,
    {required String? id, required Set<String> ids, required int seconden, required int marge}) {
  if (id == null || ids.contains(id)) return false;
  final s = t.duration?.inSeconds ?? 0;
  return seconden <= 0 || (s > 0 && (s - seconden).abs() <= marge);
}
