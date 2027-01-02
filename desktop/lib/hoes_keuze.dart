/// De hoezen waar jij zelf tussen kiest, op elk toestel hetzelfde.
///
/// Saber, 02-01-2027, over een grotere hoes die niet precies dezelfde is: *"nee laat mij kiezen in een scherm"*. De pc zoekt ze
/// ([HoesScherper]) en wisselt; een gsm, iPad, Mac of tv vraagt het hem.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'hoes_scherper.dart';

class HoesKeuzes extends ChangeNotifier {
  static final nu = HoesKeuzes();

  /// Op de pc [HoesScherper.antwoord], elders dezelfde vraag aan de pc. Null: niemand om het aan te vragen.
  Future<Map<String, dynamic>> Function(Map<String, dynamic> q)? vraag;

  List<HoesKeuze> _lijst = const [];
  List<HoesKeuze> get lijst => _lijst;

  /// Antwoorden gaan één voor één: de pc haalt bij "groter" een beeld op.
  Future<void> _rij = Future.value();

  /// Al beantwoord, maar misschien nog niet op de pc: een lijst die nu binnenkomt, zet die niet terug.
  final _onderweg = <String>{};

  /// Wanneer het laatst lukte. Een vraag zonder antwoord telt niet: een gsm vraagt al voor hij de pc gevonden heeft.
  DateTime? _laatst;
  Future<void>? _bezig;
  bool _verouderd = false, _gemist = false;

  /// Hoogstens elke [minstens] opnieuw; zonder die tijd meteen.
  Future<void> ververs({Duration minstens = Duration.zero}) {
    if (_bezig case final b?) {
      minstens == Duration.zero ? _verouderd = true : _gemist = true;
      return b;
    }
    final l = _laatst;
    if (vraag == null || l != null && DateTime.now().difference(l) < minstens) return Future.value();
    return _bezig = _vraagLijst().whenComplete(() {
      _bezig = null;
    });
  }

  Future<void> _vraagLijst() async {
    bool gelukt;
    do {
      _verouderd = _gemist = gelukt = false;
      try {
        _zet(await vraag!({'op': 'lijst'}));
        _laatst = DateTime.now();
        gelukt = true;
      } catch (_) {/* de pc is weg: dan blijft staan wat er stond */}
    } while (_verouderd || _gemist && !gelukt);
  }

  void _zet(Map<String, dynamic> j) {
    final l = j['lijst'];
    if (l is! List) return;
    _lijst = [for (final k in l.map(HoesKeuze.uit).nonNulls) if (!_onderweg.contains(k.sleutel)) k];
    notifyListeners();
  }

  /// Meteen weg uit de lijst; het ophalen gebeurt op de achtergrond. False: niet gelukt, en dan ligt de vraag er weer.
  Future<bool> kies(HoesKeuze k, {required bool groter}) {
    _onderweg.add(k.sleutel);
    _lijst = [for (final x in _lijst) if (x.sleutel != k.sleutel) x];
    notifyListeners();
    return _achteraan(k, groter ? 'groter' : 'houd');
  }

  /// Draait je laatste antwoord over [k] terug.
  Future<bool> terug(HoesKeuze k) => _achteraan(k, 'terug');

  Future<bool> _achteraan(HoesKeuze k, String op) {
    final klaar = Completer<bool>();
    _rij = _rij.then((_) async {
      Map<String, dynamic>? r;
      try {
        r = await vraag?.call({'op': op, 'k': k.sleutel});
      } catch (_) {/* zie onder */}
      _onderweg.remove(k.sleutel);
      final ok = r?['ok'] == true;
      if (r != null) {
        _zet(r);
      } else if (op != 'terug' && !_lijst.any((x) => x.sleutel == k.sleutel)) {
        _lijst = [..._lijst, k];
        notifyListeners();
      }
      klaar.complete(ok);
    });
    return klaar.future;
  }
}
