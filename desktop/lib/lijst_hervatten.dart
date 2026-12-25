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

  /// Wat dit toestel over de klaarstaande lijst meldt, in de vorm van `RadioBesturing.melding`: zo kan ze ook gepauzeerd
  /// als lijst naar een andere zone.
  Map<String, dynamic> get melding => {
        'artiest': '',
        'naam': naam,
        'lijst': lijst,
        if (gehoord.isNotEmpty) 'gehoord': gehoord,
      };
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
