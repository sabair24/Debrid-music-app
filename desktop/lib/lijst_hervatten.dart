/// Een AI-lijst die speelde toen de app dichtging, bewaard om erna verder te gaan.
///
/// **Waarom (Saber, 25-12-2026).** Op kerstavond om 21:31 startte er op de Shield een video in een andere app. Android sloot
/// Debrid Music in de achtergrond af, en daarna stond er een oude geschudde wachtrij van 2065 nummers klaar in plaats van de
/// kerstlijst. Een lijst speelt als radio, en een radio werd nergens bewaard: alleen de laatste gewone wachtrij stond op
/// schijf.
///
/// Na het opstarten staat het nummer klaar dat speelde, gepauzeerd op zijn plek. Pas als je op afspelen drukt start de
/// lijst weer, zoals bij een overname van een ander toestel (`aiLijstHier`): dan pas is de bibliotheek nodig, en dan pas
/// wordt er iets gehaald.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Welke lijst, bij welk nummer op welke plek, en wat er al van klonk (gedeelde id's).
class BewaardeLijst {
  const BewaardeLijst({
    required this.lijst,
    required this.naam,
    required this.pad,
    required this.titel,
    required this.artiest,
    this.album = '',
    this.plek = Duration.zero,
    this.gehoord = const [],
  });

  final String lijst, naam, pad, titel, artiest, album;
  final Duration plek;
  final List<String> gehoord;

  Map<String, dynamic> toJson() => {
        'lijst': lijst,
        'naam': naam,
        'pad': pad,
        'titel': titel,
        'artiest': artiest,
        'album': album,
        'positionMs': plek.inMilliseconds,
        'gehoord': gehoord,
      };

  /// Null als er iets ontbreekt waarmee niet verder te gaan is.
  static BewaardeLijst? uitJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => j[k] is String ? j[k] as String : '';
    if (s('lijst').isEmpty || s('titel').isEmpty) return null;
    final ms = j['positionMs'];
    return BewaardeLijst(
      lijst: s('lijst'),
      naam: s('naam'),
      pad: s('pad'),
      titel: s('titel'),
      artiest: s('artiest'),
      album: s('album'),
      plek: Duration(milliseconds: ms is num && ms > 0 ? ms.toInt() : 0),
      gehoord: [
        for (final x in (j['gehoord'] is List ? j['gehoord'] as List : const []))
          if (x is String) x
      ],
    );
  }

  /// Dezelfde lijst, met het nummer op [plek].
  BewaardeLijst op(Duration plek) => BewaardeLijst(
      lijst: lijst, naam: naam, pad: pad, titel: titel, artiest: artiest, album: album, plek: plek, gehoord: gehoord);

  /// Wat dit toestel over de klaarstaande lijst meldt, in de vorm van `RadioBesturing.melding`: zo kan ze ook gepauzeerd
  /// als lijst naar een andere zone.
  Map<String, dynamic> get melding => {
        'artiest': '',
        'naam': naam,
        'lijst': lijst,
        if (gehoord.isNotEmpty) 'gehoord': gehoord,
      };
}

/// Hoe het starten van een klaarstaande lijst afliep: ze speelt, de pc is er nu niet, of de lijst bestaat niet meer.
enum LijstStart { speelt, later, weg }

/// De lijst die na een herstart klaarstaat, en wat er gebeurt als je op afspelen of volgende drukt.
///
/// **De pc is er soms niet (25-12-2026).** De Shield verliest geregeld minutenlang zijn wifi, en juist dan herstart er weleens
/// iets. Lukt het starten niet, dan speelt het klaarstaande nummer alvast alleen, en blijft de lijst klaarstaan: ze gaat
/// verder na dat nummer, bij de volgende druk, of zodra de pc terug is en er niets klinkt ([pcTerug]).
class LijstHervatter {
  LijstHervatter({required this.start, required this.speelNummer, this.geduld = const Duration(seconds: 30), this.log});

  /// Start [l]; `volgende`: niet bij het klaarstaande nummer maar erna. Vlak voor het echte starten vraagt hij `nogGewenst`:
  /// een poging die te lang duurde of afgezegd is, mag niet alsnog over iets anders heen beginnen.
  final Future<LijstStart> Function(BewaardeLijst l, {required bool volgende, required bool Function() nogGewenst}) start;

  /// Het klaarstaande nummer alleen spelen.
  final void Function() speelNummer;

  /// Zo lang wacht een druk op de knop.
  final Duration geduld;
  final void Function(String)? log;

  BewaardeLijst? _lijst;
  bool _bezig = false;
  int _poging = 0;

  /// Wat er gevraagd is en nog niet lukte: dit nummer (false), het volgende (true), of niets (null).
  bool? _wil;

  BewaardeLijst? get lijst => _lijst;

  void zet(BewaardeLijst? l) {
    _lijst = l;
    _zegAf();
  }

  /// Er is op pauze gedrukt: niets begint nog vanzelf. De lijst blijft klaarstaan.
  void laatMaar() => _zegAf();

  void _zegAf() {
    _wil = null;
    _bezig = false;
    _poging++;
  }

  /// Verder met de lijst, met het nummer op [plek] (nul: nog niet open, dan de bewaarde plek). False: er staat geen lijst
  /// klaar. Start ze al, dan doet een tweede druk er niets bij: een tv laadt eerst zijn bibliotheek.
  bool hervat({bool volgende = false, Duration plek = Duration.zero}) {
    if (_bezig) return true;
    final l = _lijst;
    if (l == null) return false;
    _bezig = true;
    _wil = volgende;
    unawaited(_probeer(plek > Duration.zero ? l.op(plek) : l, volgende, ++_poging));
    return true;
  }

  /// De pc is er weer. Er was gedrukt en er klinkt niets: dan nu. [klinkt] het nummer al, dan gaat de lijst erna verder.
  bool pcTerug({required bool klinkt, required Duration plek}) {
    final wil = _wil;
    if (_bezig || klinkt || wil == null) return false;
    return hervat(volgende: wil, plek: plek);
  }

  Future<void> _probeer(BewaardeLijst l, bool volgende, int poging) async {
    var hoe = LijstStart.later;
    try {
      hoe = await start(l, volgende: volgende, nogGewenst: () => _poging == poging)
          .timeout(geduld, onTimeout: () => LijstStart.later);
    } catch (e) {
      log?.call('LIJST HERVATTEN MISLUKT: $e');
    }
    if (_poging != poging) return;
    log?.call('LIJST HERVATTEN: ${hoe.name}${volgende ? ' (volgende)' : ''} — "${l.naam}"');
    _poging++;
    _bezig = false;
    if (hoe != LijstStart.later) {
      _lijst = null;
      _wil = null;
    }
    if (hoe == LijstStart.weg || (hoe == LijstStart.later && !volgende)) speelNummer();
  }
}

/// Het bestand waarin de lijst staat. Eén handeling tegelijk: een bewaring die nog liep, mag het bestand niet terugzetten
/// nadat het gewist is.
class LijstBewaarder {
  LijstBewaarder(this._bestand);
  final File Function() _bestand;

  Future<void> _rij = Future.value();
  bool _gewist = false;

  Future<void> bewaar(BewaardeLijst l) {
    _gewist = false;
    return _rij = _rij.then((_) async {
      try {
        final f = _bestand();
        await f.parent.create(recursive: true);
        // Eerst ernaast en dan op zijn plaats: Android kan de app midden in het schrijven afsluiten, en een half bestand is
        // weer een verloren lijst.
        final nieuw = File('${f.path}.nieuw');
        await nieuw.writeAsString(jsonEncode(l.toJson()));
        await nieuw.rename(f.path);
      } catch (_) {/* geen schijf: dan is er na een herstart geen lijst, zoals voorheen */}
    });
  }

  /// Er speelt iets anders. Wordt bij elke bewaarbeurt van een gewone wachtrij gevraagd: alleen de eerste keer kijkt op schijf.
  Future<void> wis() {
    if (_gewist) return _rij;
    _gewist = true;
    return _rij = _rij.then((_) async {
      try {
        final f = _bestand();
        if (await f.exists()) await f.delete();
      } catch (_) {}
    });
  }

  Future<BewaardeLijst?> lees() async {
    await _rij;
    try {
      final f = _bestand();
      return await f.exists() ? BewaardeLijst.uitJson(jsonDecode(await f.readAsString())) : null;
    } catch (_) {
      return null;
    }
  }
}
