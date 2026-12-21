/// De discografie van elke artiest in je bibliotheek klaarzetten, op de pc.
///
/// Saber, 21-12-2026: *"dat laden van artiesten duurt toch altijd heel lang, ik snap dat hij veel aanvragen moet doen bij
/// discogs enzo, maar kan dit echt niet sneller"*. Een eerste bezoek aan een artiest kostte 4 tot 13 s (disco.log op de pc:
/// Diana Ross 12,7 s, Sidney Samson 12,2 s, Michel Delpech 11,5 s), een tweede niets: dan stond de lijst op schijf. Deze
/// veeg maakt van elk bezoek aan een artiest uit je bibliotheek een tweede bezoek, ook op de gsm, de iPad en de Mac: die
/// vragen hem aan de pc ([DiscographyService.vanDePc]).
///
/// Rustig en zonder voorrang ([zonderVoorrang]): één artiest tegelijk, met een pauze ertussen, en wat je op een scherm opent
/// gaat altijd voor. Eerst wie nog niets heeft, dan wie het langst niet ververst is.
library;

import 'dart:async';

import 'voorrang.dart';

class DiscografieVeeg {
  DiscografieVeeg({
    required this.artiesten,
    required this.bewaardOp,
    required this.bouw,
    this.bezig,
    this.log,
    this.rust = const Duration(seconds: 20),
    this.verversNa = const Duration(days: 7),
    DateTime Function()? nu,
    Future<void> Function(Duration)? wacht,
  })  : _nu = nu ?? DateTime.now,
        _wacht = wacht ?? Future<void>.delayed;

  /// De artiesten van je bibliotheek, op naam.
  final List<String> Function() artiesten;

  /// Wanneer de bewaarde discografie van een artiest gehaald werd, of null als er geen is.
  final Future<DateTime?> Function(String naam) bewaardOp;

  /// Haal en bewaar hem ([DiscographyService.bouwEnBewaar]). Onwaar: niets bewaard.
  final Future<bool> Function(String naam) bouw;

  /// Waar: stop deze ronde (de bibliotheek wordt ingelezen).
  final bool Function()? bezig;
  final void Function(String regel)? log;
  final Duration rust;
  final Duration verversNa;
  final DateTime Function() _nu;
  final Future<void> Function(Duration) _wacht;

  /// Zoveel keer na elkaar niets bewaard: dan is het internet weg, of een bron, en wacht de rest op de volgende ronde.
  static const kOpgevenNa = 5;

  bool _loopt = false;
  bool _stop = false;

  /// Stopt de ronde die loopt, na de artiest van dit moment.
  void stop() => _stop = true;

  /// Eén ronde. Loopt er al een, dan niets.
  Future<({int gebouwd, int mislukt, int nogTeDoen})> ronde() async {
    if (_loopt) return (gebouwd: 0, mislukt: 0, nogTeDoen: 0);
    _loopt = true;
    _stop = false;
    var gebouwd = 0, mislukt = 0, naElkaar = 0;
    try {
      final ontbreekt = <String>[];
      final oud = <(String, DateTime)>[];
      final gezien = <String>{};
      for (final naam in artiesten()) {
        if (naam.trim().isEmpty || !gezien.add(naam.toLowerCase())) continue;
        final op = await bewaardOp(naam);
        if (op == null) {
          ontbreekt.add(naam);
        } else if (_nu().difference(op) > verversNa) {
          oud.add((naam, op));
        }
      }
      oud.sort((a, b) => a.$2.compareTo(b.$2));
      final lijst = [...ontbreekt, for (final (n, _) in oud) n];
      for (var i = 0; i < lijst.length; i++) {
        if (_stop || (bezig?.call() ?? false)) return (gebouwd: gebouwd, mislukt: mislukt, nogTeDoen: lijst.length - i);
        var gelukt = false;
        try {
          gelukt = await zonderVoorrang(() => bouw(lijst[i]));
        } catch (_) {/* telt als mislukt */}
        if (gelukt) {
          gebouwd++;
          naElkaar = 0;
        } else {
          mislukt++;
          if (++naElkaar >= kOpgevenNa) {
            log?.call('veeg: $naElkaar keer na elkaar niets, de rest de volgende ronde');
            return (gebouwd: gebouwd, mislukt: mislukt, nogTeDoen: lijst.length - i - 1);
          }
        }
        if (i < lijst.length - 1) await _wacht(rust);
      }
      return (gebouwd: gebouwd, mislukt: mislukt, nogTeDoen: 0);
    } finally {
      _loopt = false;
    }
  }
}
