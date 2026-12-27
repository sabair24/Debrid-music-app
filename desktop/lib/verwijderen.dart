/// Een nummer dat jij zelf verwijdert, is een nummer dat je niet meer wil.
///
/// Saber, 27-12-2026, over DJ Khaled — "Brother", gewist op de Mac terwijl de tv het speelde: *"muziek die ik manueel
/// verwijder moet ook effectief verwijderd worden, gelijk van welk toestel … het moet stoppen en naar het volgende
/// gaan, is er geen volgende moet het stoppen"*, en *"als ik manueel een liedje verwijder moet alles weg, dit is teken
/// dat ik dit liedje niet wil in men BIBliotheek"*.
///
/// Drie dingen dus, en ze staan elk op hun plek:
///
/// - **Alles van het nummer.** Ook zijn cd-, studio- en vinylversie ([LibraryStore.verwijderNummers]). Die ochtend ging
///   alleen de cd weg; de scan maakte 19 s later van de studioversie het nummer, en "Brother" stond er weer.
/// - **Overal.** Elk toestel en elke speaker laat het los en gaat naar het volgende (`LanServer.vergeetOveral`).
/// - **Voorgoed.** De radio, een wens of een opwaardering die nog liep, haalt het niet terug ([NummerNietMeer]). Haal
/// je   het zelf opnieuw, dan wil je het weer: het vervalt zodra het nummer in je bibliotheek staat.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'organize.dart' show opnameSleutel;
import 'paths.dart';

/// Eén nummer dat je verwijderde: de paden van alles wat ervan op schijf stond, en de ids waaronder de toestellen het
/// kennen.
typedef Weggegooid = ({String artiest, String titel, List<String> paden, List<String> ids});

/// Hoeveel nummers de pc hoogstens onthoudt.
const int kNietMeerHoogstens = 5000;

/// Hoeveel ids een toestel dat (weer) verbindt hoogstens krijgt: wat er weg is sinds het er niet was.
const int kNietMeerIds = 300;

/// De nummers die je zelf verwijderde (alleen op de pc). Zie boven.
class NummerNietMeer {
  NummerNietMeer({this.bestand});

  /// Waar het op schijf staat; null in een toets.
  final File? bestand;

  /// Op volgorde van verwijderen: het laatste achteraan.
  final Map<String, ({String artiest, String titel})> _nummers = {};
  final Set<String> _ids = {};

  static String? _sleutel(String? artiest, String? titel) =>
      (artiest ?? '').trim().isEmpty || (titel ?? '').trim().isEmpty ? null : opnameSleutel(artiest!, titel!);

  /// De ids van wat er weg is, voor een toestel dat er toen niet was.
  Iterable<String> get ids => _ids;

  /// Verwijderde je dit nummer zelf?
  bool bevat(String? artiest, String? titel) => _nummers.containsKey(_sleutel(artiest, titel));

  Future<void> zet(Iterable<Weggegooid> nummers) async {
    for (final n in nummers) {
      if (_sleutel(n.artiest, n.titel) case final k?) {
        _nummers.remove(k);
        _nummers[k] = (artiest: n.artiest, titel: n.titel);
      }
      _ids
        ..removeAll(n.ids)
        ..addAll(n.ids);
    }
    while (_nummers.length > kNietMeerHoogstens) {
      _nummers.remove(_nummers.keys.first);
    }
    while (_ids.length > kNietMeerIds) {
      _ids.remove(_ids.first);
    }
    await bewaar();
  }

  /// Je haalt het zelf opnieuw: vanaf nu wil je het weer.
  Future<void> haalWeg(String artiest, String titel) async {
    if (_nummers.remove(_sleutel(artiest, titel)) != null) await bewaar();
  }

  /// Na een scan: wat weer in je bibliotheek staat, wil je weer. [heb]: staat dit nummer er? [kent]: kent de
  /// bibliotheek dit id?
  Future<void> ruimOp({
    required bool Function(String artiest, String titel) heb,
    required bool Function(String id) kent,
  }) async {
    final voor = _nummers.length + _ids.length;
    _nummers.removeWhere((_, n) => heb(n.artiest, n.titel));
    _ids.removeWhere(kent);
    if (_nummers.length + _ids.length != voor) await bewaar();
  }

  bool get isLeeg => _nummers.isEmpty && _ids.isEmpty;

  void wis() {
    _nummers.clear();
    _ids.clear();
  }

  Future<void> laad() async {
    final f = bestand;
    if (f == null) return;
    try {
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      for (final n in (j['nummers'] as List? ?? const [])) {
        if (n is! Map) continue;
        final artiest = '${n['artiest'] ?? ''}', titel = '${n['titel'] ?? ''}';
        if (_sleutel(artiest, titel) case final k?) _nummers[k] = (artiest: artiest, titel: titel);
      }
      _ids.addAll([for (final i in (j['ids'] as List? ?? const [])) if (i is String && i.isNotEmpty) i]);
    } catch (e) {
      debugPrint('nummer_niet_meer.json onleesbaar: $e');
    }
  }

  Future<void> bewaar() async {
    final f = bestand;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'nummers': [for (final n in _nummers.values) {'artiest': n.artiest, 'titel': n.titel}],
        'ids': _ids.toList(),
      }));
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('nummer_niet_meer.json niet bewaard: $e');
    }
  }
}

/// Het bestand. **In een toets niets naar schijf**: de appmap is daar die van de echte app.
File? nummerNietMeerBestand() => Platform.environment.containsKey('FLUTTER_TEST')
    ? null
    : File('$appDir${Platform.pathSeparator}nummer_niet_meer.json');

/// Eén voor de hele app (op de pc).
final NummerNietMeer nummerNietMeer = NummerNietMeer(bestand: nummerNietMeerBestand());

String _bestanden(int n) => '$n bestand${n == 1 ? '' : 'en'}';

/// Wat het venster zegt vóór je verwijdert: [nummers] nummers, met samen [versies] andere versies ernaast.
String verwijderUitleg(int nummers, int versies) {
  final wat = '$nummers nummer${nummers == 1 ? '' : 's'}';
  final erbij = versies == 0
      ? ''
      : ', met alle versies ${nummers == 1 ? 'ervan' : 'erbij'} (${_bestanden(nummers + versies)})';
  return 'Dit gaat over $wat$erbij. Het stopt overal met spelen, en de app haalt het niet vanzelf terug.\n\n'
      '• Alleen uit bibliotheek: het blijft op je pc staan, maar verdwijnt uit de app.\n'
      '• Ook van pc: de bestanden worden definitief verwijderd.';
}

/// Wat er werkelijk gebeurde: [weg] bestanden gewist, en [bleven] konden niet weg.
String verwijderMelding(String wat, {required bool vanSchijf, required int weg, required int bleven}) {
  if (!vanSchijf) return '$wat uit je bibliotheek gehaald (bestanden staan er nog).';
  final rest = bleven == 0
      ? ''
      : ' ${_bestanden(bleven)} kon${bleven == 1 ? '' : 'den'} niet weg: nog in gebruik. Probeer het zo nog eens.';
  if (weg == 0 && bleven > 0) return '$wat is niet verwijderd.$rest';
  return '$wat verwijderd — ${_bestanden(weg)} van je pc gewist.$rest';
}
