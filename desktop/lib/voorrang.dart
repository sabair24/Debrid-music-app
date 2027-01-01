/// Voorrang voor wat iemand nu op een scherm wacht.
///
/// Elke bron heeft één wachtrij voor het hele proces: MusicBrainz één vraag per 1,1 s, Discogs zestig per minuut, Deezer
/// vijftig per vijf seconden, TheAudioDB één per drie seconden. Op de pc staat daar bijna altijd achtergrondwerk in: de veeg
/// die uitzoekt wie elke artiest is, de feiten, de hoezen. Gemeten in warm.log op 21-12-2026: een vraag stond 8 tot 15 s in
/// de rij bij MusicBrainz. Saber, 21-12-2026: *"dat laden van artiesten duurt toch altijd heel lang"*.
///
/// Wie in [metVoorrang] loopt, gaat in elke [Wachtrij] vóór alles wat zonder voorrang wacht. Onderling blijft de volgorde, en
/// de afstand tussen twee vragen blijft wat de bron vraagt: voorrang is geen voorkruipen bij de bron, alleen in onze eigen rij.
///
/// De voorrang zit in de [Zone], en reist zo mee door elke `await`, timer en latere vraag van wat er gestart werd. Wat zelf
/// achtergrondwerk start, doet dat in [zonderVoorrang], anders liep die veeg voortaan met voorrang.
library;

import 'dart:async';
import 'dart:collection';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

const _sleutel = #debridMusicVoorrang, _opnieuw = #debridMusicOpnieuw, _versheid = #debridMusicVersheid,
    _rustig = #debridMusicRustig;

/// [werk] met voorrang: elke vraag die het onderweg aan een bron stelt, ook later en ook na het verlaten van het scherm.
R metVoorrang<R>(R Function() werk) => runZoned(werk, zoneValues: {_sleutel: true});

/// [werk] uitdrukkelijk zonder voorrang, ook als wie het start er een had. Voor achtergrondwerk dat van een scherm uit
/// begint.
R zonderVoorrang<R>(R Function() werk) => runZoned(werk, zoneValues: {_sleutel: false});

/// [werk], en een storing die de bron net gaf telt niet: vraag het nog eens. Voor "Probeer opnieuw", en voor wie iets opent dat
/// op de achtergrond mislukte. Een echt "bestaat niet" blijft gewoon onthouden.
R opnieuwVragen<R>(R Function() werk) => runZoned(werk, zoneValues: {_opnieuw: true});

/// Lang werk waar niemand op wacht (de boekjes van je hele bibliotheek): dat wacht voor elke vraag nog eens twee
/// beurten, buiten de rij.
///
/// MusicBrainz telt per huis en niet per toestel, en weigert boven één vraag per seconde alles. De pc haalde boekjes op dat
/// tempo, en "Staat ook op…" op de Mac kreeg niets meer terug (Saber, 01-01-2027, Street Life; 863 keer "druk" in warm.log).
/// Zodra [haast] ja zegt (iemand opent net dit boekje), gaat de rest gewoon door.
R rustigAan<R>(R Function() werk, {required bool Function() haast}) => runZoned(werk, zoneValues: {_rustig: haast});

bool get doetRustig {
  final haast = Zone.current[_rustig];
  return haast is bool Function() && !haast() && !heeftVoorrang;
}

/// Mag een onthouden storing overgeslagen worden?
bool get vraagtOpnieuw => Zone.current[_opnieuw] == true;

/// Hoe oud een bewaard antwoord mag zijn voor wat er in [run] loopt.
///
/// Een antwoord van MusicBrainz blijft anders voor altijd staan. Voor de meeste dingen is dat goed, maar scans komen er bij:
/// op 31-12-2026 kende de pc van "Come Into My Life" één scan (augustus) en stonden er zeven.
class Versheid {
  Versheid(this.grens, {this.vers = false});

  final Duration grens;

  /// Vraag wat ouder is opnieuw. Zonder dit wordt het gewoon gebruikt, en gaat alleen [oud] aan.
  final bool vers;

  /// Er kwam een antwoord langs dat ouder was dan [grens].
  bool oud = false;

  static Versheid? get nu => Zone.current[_versheid] as Versheid?;
  R run<R>(R Function() werk) => runZoned(werk, zoneValues: {_versheid: this});
}

/// Loopt de code die dit vraagt met voorrang?
bool get heeftVoorrang => Zone.current[_sleutel] == true;

/// Eén rij voor één bron: beurten met een tussenpoos, wie voorrang heeft eerst.
///
/// De rij geeft een BEURT om te vertrekken, en houdt de vraag zelf niet vast: zie lane_pacing_test.dart. Wat een beurt
/// kreeg en daarna faalt, houdt niemand tegen.
class Wachtrij {
  Wachtrij({Future<void> Function(Duration)? wacht}) : _wacht = wacht ?? Future<void>.delayed;

  final Future<void> Function(Duration) _wacht;
  final _voor = Queue<_Plek>();
  final _achter = Queue<_Plek>();
  DateTime _laatste = DateTime.fromMillisecondsSinceEpoch(0);
  bool _pompt = false;

  /// Hoeveel er nu op een beurt wachten.
  int get wachtend => _voor.length + _achter.length;

  /// Een beurt, op zijn vroegst [poos] na de vorige. [voorrang] null: zoals de code die vraagt loopt ([heeftVoorrang]).
  ///
  /// [poos] mag ook een functie zijn die pas beslist als deze vraag vooraan staat: Discogs rekent dan met het budget van
  /// dat moment ([DiscogsService]). [sleutel]: waarmee [verhoog] hem terugvindt.
  Future<void> beurt(Duration poos, {bool? voorrang, Object? sleutel}) =>
      beurtMet((_) => poos, voorrang: voorrang, sleutel: sleutel);

  Future<void> beurtMet(Duration Function(bool voorrang) poos, {bool? voorrang, Object? sleutel}) {
    final met = voorrang ?? heeftVoorrang;
    final plek = _Plek(Completer<void>(), poos, sleutel, met);
    (met ? _voor : _achter).add(plek);
    if (!_pompt) unawaited(_pomp());
    return plek.klaar.future;
  }

  /// Een vraag die al zonder voorrang wachtte, krijgt die alsnog: iemand op een scherm wacht nu op hetzelfde antwoord.
  /// Gemeten op de artiestpagina: de zoekvraag naar een artiest gaat ook uit van de veeg op de achtergrond, en wie
  /// zich bij die vraag aansloot ([MusicBrainzService], [DiscogsService] delen een vraag die al onderweg is), stond anders
  /// achteraan.
  bool verhoog(Object sleutel) {
    for (final p in _achter) {
      if (p.sleutel == sleutel) {
        _achter.remove(p);
        p.voorrang = true;
        _voor.add(p);
        return true;
      }
    }
    return false;
  }

  Future<void> _pomp() async {
    _pompt = true;
    try {
      while (_voor.isNotEmpty || _achter.isNotEmpty) {
        final kop = (_voor.isNotEmpty ? _voor : _achter).first;
        final poos = kop.poos(kop.voorrang);
        // Opnieuw kijken na het wachten, tot de tijd echt om is: een klok kan een fractie te vroeg afgaan (gemeten op de
        // bouwstraat, 10-10-2026, deezerbaan.dart). Een klok die terugsprong (negatief) wacht niet: anders stond de rij een
        // uur stil (musicbrainz.dart, laneSlot).
        //
        // De tijd komt van [clock]: in de app de echte, in een schermtoets dezelfde neptijd als die van de klokken. Met
        // `DateTime.now()` liep de echte tijd daar niet mee, en wachtte de rij keer op keer opnieuw: na de toets stond er
        // nog een klok (nu_speelt_foto_groter_test, 21-12-2026).
        var sinds = clock.now().difference(_laatste);
        while (!sinds.isNegative && sinds < poos) {
          await _wacht(poos - sinds);
          sinds = clock.now().difference(_laatste);
        }
        // Na het wachten opnieuw kiezen: wie intussen met voorrang kwam, gaat voor.
        final volgende = (_voor.isNotEmpty ? _voor : _achter).removeFirst();
        _laatste = clock.now();
        volgende.klaar.complete();
      }
    } finally {
      _pompt = false;
    }
  }

  /// De vorige beurt vergeten: de volgende hoeft geen afstand te houden.
  void vergeet() => _laatste = DateTime.fromMillisecondsSinceEpoch(0);

  @visibleForTesting
  void zetLaatsteVoorToets(DateTime t) => _laatste = t;
}

class _Plek {
  _Plek(this.klaar, this.poos, this.sleutel, this.voorrang);
  final Completer<void> klaar;
  final Duration Function(bool voorrang) poos;
  final Object? sleutel;
  bool voorrang;
}
