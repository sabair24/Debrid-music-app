/// De wachter die kerstnummers naar je kerstverzameling brengt (lib/kerstwacht.dart; Saber, 16-12-2026).
library;

import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/kerstwacht.dart';
import 'package:debridmusic/lan/ids.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/verzameling.dart';
import 'package:flutter_test/flutter_test.dart';

const _wortel = 'D:/m';
final _nu = DateTime(2026, 12, 16, 12);

String? _id(Track t) => trackIdFor(t.path, _wortel);

Track _t(String artiest, String titel, {String? in_, Duration oud = const Duration(days: 3), String album = ''}) {
  final rel = 'DebridMusic Downloads/Singles/$artiest/$titel.flac';
  return Track(
      path: '$_wortel/${in_ == null ? rel : relInVerzameling(rel, in_)}',
      title: titel,
      artist: artiest,
      album: album,
      addedMs: _nu.subtract(oud).millisecondsSinceEpoch);
}

/// Een bibliotheek in het geheugen die verhuist zoals de echte: een nieuw pad, hetzelfde id.
class _Bib {
  _Bib(this.nummers);
  List<Track> nummers;
  final gevraagd = <(List<String>, String)>[];
  final vast = <String>{};

  Future<({int verhuisd, int bezet})> verhuis(List<String> paden, String naam) async {
    gevraagd.add((paden, naam));
    var bezet = 0;
    nummers = [
      for (final t in nummers)
        if (!paden.contains(t.path))
          t
        else if (vast.contains(t.title) && ++bezet > 0)
          t
        else
          Track(
              path: '$_wortel/${relInVerzameling(t.path.substring(_wortel.length + 1), naam)}',
              title: t.title,
              artist: t.artist,
              album: t.album,
              addedMs: t.addedMs)
    ];
    return (verhuisd: paden.length - bezet, bezet: bezet);
  }

  String? waar(String titel) => nummers.firstWhere((t) => t.title == titel).verzameling;
}

void main() {
  late Directory map;
  late File bestand;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_kerst_');
    setAppDirForTest(map.path);
    bestand = File('${map.path}${Platform.pathSeparator}kerst.json');
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  Kerstwacht wacht(_Bib bib,
          {List<String> namen = const ['Vocal jazz', 'Kerstmuziek'],
          bool Function(Track t)? nogNiet,
          DateTime Function()? klok,
          Map<String, List<Track>> Function()? uitLijsten,
          bool Function(Track t)? inGebruik,
          void Function(String)? log}) =>
      Kerstwacht(
          uitLijsten: uitLijsten,
          inGebruik: inGebruik,
          nummers: () => bib.nummers,
          idVan: _id,
          verzamelingen: () => namen,
          verhuis: bib.verhuis,
          nogNiet: nogNiet ?? (_) => false,
          bestand: bestand,
          log: log,
          klok: klok ?? () => _nu);

  // Saber, 24-12-2026: "vermeng de kerstliedjes niet in men bibliotheek".
  group('wat voor een AI-lijst binnenkwam', () {
    Map<String, List<Track>> Function() uit(_Bib bib, Set<String> titels) => () => {
          'Kerstavond & Feest': [for (final t in bib.nummers) if (titels.contains(t.title)) t]
        };

    test('gaat naar de verzameling van die lijst, ook op proef bij een radio en ook geen kerst', () async {
      final bib = _Bib([
        _t('Andy Williams', 'Its the Most Wonderful Time of the Year', oud: const Duration(minutes: 3)),
        _t('Kool & The Gang', 'Celebration', oud: const Duration(minutes: 3)),
        _t('Queen', 'Innuendo'),
      ]);
      final regels = <String>[];
      final w = wacht(bib,
          nogNiet: (_) => true, // staat in de notitie van een radio
          uitLijsten: uit(bib, {'Its the Most Wonderful Time of the Year', 'Celebration'}),
          log: regels.add);
      expect(await w.kijk(), 2);
      expect(bib.waar('Its the Most Wonderful Time of the Year'), 'Kerstavond & Feest');
      expect(bib.waar('Celebration'), 'Kerstavond & Feest');
      expect(bib.waar('Innuendo'), isNull);
      expect(regels.single, contains('2 naar "Kerstavond & Feest"'));
      expect(await w.kijk(), 0);
    });

    test('niet terwijl het speelt of net landde; daarna wel', () async {
      final bib = _Bib([
        _t('Kool & The Gang', 'Celebration', oud: const Duration(minutes: 3)),
        _t('Earth, Wind & Fire', 'September', oud: const Duration(seconds: 20)),
      ]);
      var speelt = true;
      var nu = _nu;
      final w = wacht(bib,
          klok: () => nu,
          inGebruik: (t) => speelt && t.title == 'Celebration',
          uitLijsten: uit(bib, {'Celebration', 'September'}));
      expect(await w.kijk(), 0);
      speelt = false;
      nu = _nu.add(const Duration(minutes: 5));
      expect(await w.kijk(), 2);
    });

    test('zet je het zelf terug, dan blijft het daar — ook na een herstart', () async {
      final bib = _Bib([_t('Kool & The Gang', 'Celebration', in_: 'Kerstavond & Feest')]);
      expect(await wacht(bib, uitLijsten: uit(bib, {'Celebration'})).kijk(), 0);
      bib.nummers = [_t('Kool & The Gang', 'Celebration')];
      expect(await wacht(bib, uitLijsten: uit(bib, {'Celebration'})).kijk(), 0);
      expect(bib.waar('Celebration'), isNull);
    });

    test('stond het bestand open, dan een halfuur later opnieuw', () async {
      final bib = _Bib([_t('Kool & The Gang', 'Celebration')])..vast.add('Celebration');
      var nu = _nu;
      final w = wacht(bib, klok: () => nu, uitLijsten: uit(bib, {'Celebration'}));
      expect(await w.kijk(), 0);
      expect(await w.kijk(), 0);
      expect(bib.gevraagd, hasLength(1));
      bib.vast.clear();
      nu = _nu.add(const Duration(minutes: 31));
      expect(await w.kijk(), 1);
    });
  });

  test('DE KERN: kerst uit je bibliotheek en uit een andere verzameling gaat naar Kerstmuziek', () async {
    final bib = _Bib([
      _t('Mariah Carey', 'All I Want for Christmas Is You'),
      _t('Mariah Carey', 'Hero'),
      _t('Michael Bublé', 'Holly Jolly Christmas', in_: 'Vocal jazz'),
      _t('Michael Bublé', 'Feeling Good', in_: 'Vocal jazz'),
    ]);
    final ids = {for (final t in bib.nummers) t.title: _id(t)};
    expect(await wacht(bib).kijk(), 2);
    expect(bib.waar('All I Want for Christmas Is You'), 'Kerstmuziek');
    expect(bib.waar('Holly Jolly Christmas'), 'Kerstmuziek');
    expect(bib.waar('Hero'), isNull);
    expect(bib.waar('Feeling Good'), 'Vocal jazz');
    expect({for (final t in bib.nummers) t.title: _id(t)}, ids, reason: 'hetzelfde id: je lijsten gaan mee');
  });

  test('heb je er nog geen, dan heet ze Kerstmuziek; heet ze anders, dan die', () async {
    final a = _Bib([_t('Wham!', 'Last Christmas')]);
    await wacht(a, namen: const []).kijk();
    expect(a.waar('Last Christmas'), 'Kerstmuziek');
    final b = _Bib([_t('Wham!', 'Last Christmas')]);
    bestand.deleteSync();
    await wacht(b, namen: const ['Kerst']).kijk();
    expect(b.waar('Last Christmas'), 'Kerst');
  });

  test('zet je het zelf terug, dan blijft het daar — ook na een herstart', () async {
    final bib = _Bib([_t('Wham!', 'Last Christmas')]);
    final w = wacht(bib);
    expect(await w.kijk(), 1);
    bib.nummers = [_t('Wham!', 'Last Christmas')]; // "Terug naar je bibliotheek"
    expect(await w.kijk(), 0);
    expect(await wacht(bib).kijk(), 0, reason: 'een verse wachter leest wat er al eens stond');
    expect(bib.waar('Last Christmas'), isNull);
  });

  test('ook wat al in Kerstmuziek stond voor de wachter er was, mag je terugzetten', () async {
    final bib = _Bib([_t('Slade', 'Merry Xmas Everybody', in_: 'Kerstmuziek')]);
    final w = wacht(bib);
    expect(await w.kijk(), 0);
    expect(bib.gevraagd, isEmpty);
    bib.nummers = [_t('Slade', 'Merry Xmas Everybody')];
    expect(await w.kijk(), 0);
  });

  test('wat speelt, in een rij staat of op proef is, en wat net landde, wacht op een volgende ronde', () async {
    var speelt = true;
    var nu = _nu;
    final bib = _Bib([
      _t('Wham!', 'Last Christmas'),
      _t('Slade', 'Merry Xmas Everybody', oud: const Duration(minutes: 2)),
    ]);
    final w = wacht(bib, nogNiet: (t) => speelt && t.title == 'Last Christmas', klok: () => nu);
    expect(await w.kijk(), 0);
    expect(bib.gevraagd, isEmpty);
    speelt = false;
    expect(await w.kijk(), 1);
    expect(bib.waar('Merry Xmas Everybody'), isNull);
    nu = nu.add(kKerstRust);
    expect(await w.kijk(), 1);
    expect(bib.waar('Merry Xmas Everybody'), 'Kerstmuziek');
  });

  test('een bestand dat openstaat: pas na een half uur opnieuw, en niet elke ronde', () async {
    var nu = _nu;
    final regels = <String>[];
    final bib = _Bib([_t('Wham!', 'Last Christmas')])..vast.add('Last Christmas');
    final w = wacht(bib, klok: () => nu, log: regels.add);
    expect(await w.kijk(), 0);
    expect(regels.single, contains('1 nog in gebruik'));
    nu = nu.add(kKerstElke);
    await w.kijk();
    expect(bib.gevraagd, hasLength(1));
    bib.vast.clear();
    nu = nu.add(kKerstOpnieuw);
    expect(await w.kijk(), 1);
  });

  test('een geheugen dat niet te lezen valt, is geen leeg geheugen: dan verhuist er niets', () async {
    bestand.writeAsStringSync('{kapot');
    final bib = _Bib([_t('Wham!', 'Last Christmas')]);
    expect(await wacht(bib).kijk(), 0);
    expect(bib.gevraagd, isEmpty);
    expect(bestand.readAsStringSync(), '{kapot');
    bestand.writeAsStringSync(jsonEncode({'gezien': <String>[]}));
    expect(await wacht(bib).kijk(), 1);
  });

  test('met de echte bibliotheek: het bestand staat in de map van Kerstmuziek, onder hetzelfde id', () async {
    final sep = Platform.pathSeparator;
    final wortel = '${map.path}${sep}muziek';
    final oud = File('$wortel${sep}DebridMusic Downloads${sep}Singles${sep}Wham!${sep}Last Christmas.flac')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(4096, 1));
    final lib = LibraryStore()
      ..rootPath = wortel
      ..configDirOverride = map.path;
    lib.tracks.add(Track(path: oud.path, title: 'Last Christmas', artist: 'Wham!', album: ''));
    await Kerstwacht(
      nummers: () => lib.tracks,
      idVan: (t) => trackIdFor(t.path, wortel),
      verzamelingen: () => lib.verzamelingNamen,
      verhuis: lib.naarVerzameling,
      nogNiet: (_) => false,
      bezig: () => lib.scanning,
      bestand: bestand,
    ).kijk();
    final nieuw = File('$wortel${sep}DebridMusic Downloads${sep}Verzamelingen${sep}Kerstmuziek${sep}Singles${sep}Wham!'
        '${sep}Last Christmas.flac');
    expect(nieuw.existsSync(), isTrue);
    expect(oud.existsSync(), isFalse);
    expect(trackIdFor(nieuw.path, wortel), trackIdFor(oud.path, wortel));
    // Een rij van vóór de verhuizing kent het oude pad nog, ook na een herstart (resume_queue.json).
    final rev = lib.metaRev;
    expect(lib.trackByPath(oud.path)?.path, nieuw.path);
    await lib.naarVerzameling([nieuw.path], null);
    expect(lib.metaRev, greaterThan(rev), reason: 'anders slaat de speler zijn ronde over');
    expect(lib.trackByPath(nieuw.path)?.path, oud.path, reason: 'en terug');
    expect(lib.trackByPath(oud.path.replaceAll('Last', 'First')), isNull);
  });

  test('aangesloten op de pc: niet onder een radio, een rij of een proef vandaan', () {
    final m = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final stuk = m.substring(m.indexOf('      Kerstwacht(\n'), m.indexOf("log: downloads.logRegel,\n      ).start();"));
    expect(stuk, contains('radio.inNotitie(t.path)'));
    expect(stuk, contains('library.inEenRij?.call(t.path, vooruit: kKerstVooruit)'));
    expect(m, contains('    ], vooruit: vooruit);'));
    expect(stuk, contains('radioOpProefIds.contains(library.gedeeldId(t.path))'));
    expect(stuk, contains('await verzamelingen.maak(naam);'));
    final voor = m.substring(0, m.indexOf('      Kerstwacht(\n'));
    expect(voor.substring(voor.lastIndexOf('    if (mode.owner')),
        startsWith("    if (mode.owner && !Platform.environment.containsKey('FLUTTER_TEST'))"),
        reason: 'alleen de pc verhuist bestanden');
    expect(m, contains('kerstBestemming = () => kerstVerzamelingUit(alleVerzamelingNamen(library, verzamelingen));'));
  });
}
