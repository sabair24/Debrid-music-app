// De discografie op de artiestpagina verschoof bij elke bron die binnenkwam: Deezer, dan MusicBrainz,
// dan Discogs, dan de hoezen van het archief, dan de gastoptredens. Saber, 18-10-2026: "pas tonen als
// hij compleet is — maar dan duurt het langer, dus zoek een oplossing om zo snel mogelijk alles te
// laden". De lijst staat er nu één keer, alleen hoezen vullen nog aan; en een vraag die al onderweg
// is, wordt gedeeld in plaats van nog eens op de baan gezet.
import 'dart:io';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/discography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DiscoRelease plaat(String titel, {String? hoes, String datum = '1990-01-01'}) =>
      DiscoRelease(title: titel, kind: RecordKind.album, firstDate: datum, cover: hoes);

  group('toonVast', () {
    test('een hoes die later binnenkomt, laat geen weggezeefde regel alsnog verschijnen', () {
      final a = plaat('Een', hoes: 'https://x/een.jpg');
      final b = plaat('Twee');
      final vast = bevriesDiscografie([a, b], zeefHoezen: true);
      final voor = toonVast(vast, const {});
      expect(voor.rijen.map((r) => r.title), ['Een']);
      final na = toonVast(vast, {b.key: 'https://x/twee.jpg'});
      expect(na.rijen.map((r) => r.title), ['Een'], reason: 'dan schuift alles eronder op');
      expect(na.zonderHoes, 1);
    });

    test('een getoonde regel zonder hoes krijgt de hoes die binnenkomt, op dezelfde plek', () {
      final a = plaat('Een', hoes: 'https://x/een.jpg');
      final b = plaat('Twee');
      final vast = bevriesDiscografie([a, b], zeefHoezen: false);
      final na = toonVast(vast, {b.key: 'https://x/twee.jpg'});
      expect(na.rijen.map((r) => r.title), ['Een', 'Twee']);
      expect(na.rijen[1].cover, 'https://x/twee.jpg');
      // Een hoes die er al was, wordt niet verdrongen.
      expect(toonVast(vast, {a.key: 'https://x/ander.jpg'}).rijen.first.cover, 'https://x/een.jpg');
    });

    test('"Toon alles" toont de hele vastgezette lijst', () {
      final vast = bevriesDiscografie([plaat('Een', hoes: 'h'), plaat('Twee')], zeefHoezen: true);
      expect(toonVast(vast, const {}, toonAlles: true).rijen, hasLength(2));
    });

    test('heruitgaves worden bij het vastzetten gevouwen, zoals bij het tekenen', () {
      final vast = bevriesDiscografie(
          [plaat('Bad', hoes: 'h', datum: '1987-08-31'), plaat('Bad 25', hoes: 'h', datum: '2012-09-18')],
          zeefHoezen: true);
      expect(vast.samen.firstWhere((r) => r.title == 'Bad 25').kind, RecordKind.albumVersie);
    });
  });

  group('de aansluiting', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

    test('de artiestpagina tekent niet per bron, en zet de lijst één keer vast', () {
      final main = bron('lib/main.dart');
      final begin = main.indexOf('final uit = await Future.wait([');
      expect(begin, greaterThan(0));
      final eind = main.indexOf(']);', begin);
      expect(main.substring(begin, eind), isNot(contains('setState')),
          reason: 'elke bron die zelf tekent, verschuift de lijst');
      expect(main, contains('if (eerste) {\n        _vast = bevriesDiscografie(alles, zeefHoezen: zeefHoezen);'));
      // Een derde sinds 21-12-2026 (Saber: "Na 1 s, Discogs vult aan"): na Deezer en MusicBrainz samen als Discogs te
      // lang wegblijft. Wat Discogs daarna brengt, komt achteraan ([laatBij]); er verschuift niets.
      expect('_vast = bevriesDiscografie('.allMatches(main).length, 3,
          reason: 'bewaard, de eerste keer, of zonder een trage Discogs');
      expect(main, contains('_vast = bevriesDiscografie(lijst, zeefHoezen: false);'),
          reason: 'zonder de hoezen van Discogs mag de hoesregel nog niets weghalen');
    });

    // Sinds 20-10-2026 samen met de maxisingles en remixalbums (`nakijken`): ook die alleen naar schijf.
    test('gastoptredens gaan naar schijf en niet op het scherm', () {
      final main = bron('lib/main.dart');
      expect(main, isNot(contains('setState(() => _gasten')));
      expect(main, isNot(contains('setState(() => _maxisingles')));
      expect(main,
          contains('    _gasten = nagekeken.gasten;\n    _maxisingles = nagekeken.maxisingles;\n'
              '    _remixAlbums = nagekeken.remixAlbums;\n    _bewaar(svc, naam);'));
    });

    test('een halve lijst wordt niet bewaard, en bewaren gaat achter elkaar', () {
      final main = bron('lib/main.dart');
      expect(main,
          contains('_magBewaren = alles.isNotEmpty && !uit.any((u) => u.status == BronStatus.onbereikbaar);'));
      expect(main, contains('_bewaarRij = _bewaarRij.then((_) async {'));
      final dienst = bron('lib/discography_service.dart');
      expect(dienst, contains("if (zeefHoezen != null) 'zeefHoezen': zeefHoezen,"));
      expect(dienst, contains("zeefHoezen: j['zeefHoezen'] is bool ? j['zeefHoezen'] as bool : null,"));
    });

    test('de artiestpagina: met voorrang, niet op een trage Discogs wachten, het late achteraan (21-12-2026)', () {
      final s = bron('lib/main.dart');
      expect(s, contains('void _begin() => metVoorrang(_beginNu);'));
      expect(s, contains('await Future.any<BronUitkomst?>([dgF, Future.delayed(kDiscogsUitstel, () => null)]);'));
      expect(s, contains('final blokken = laatAchteraan(inBlokken(rijen, _sort, bezit), _laat);'));
      expect(s, contains('_vast = (samen: [..._vast!.samen, ...erbij], zeefHoezen: _vast!.zeefHoezen);'));
      expect(s,
          contains('if (bewaard != null && bewaard.vanPc && !bewaard.ouderDan(DiscographyService.verversNa) && _vast != null) {'));
      expect(s, contains('unawaited(dgF.then((_) => mounted ? _laadVinyl(svc, mbid) : null));'));
      expect(s, contains('await zonderVoorrang(() => svc.nakijken(naam, vers));'));
    });

    test('MusicBrainz en Discogs delen een vraag die al onderweg is', () {
      for (final p in ['lib/musicbrainz.dart', 'lib/discogs.dart']) {
        final s = bron(p);
        expect(s, contains('static final Map<String, Future<Map<String, dynamic>?>> _onderweg = {};'), reason: p);
        expect(s, contains('    final bezig = _onderweg[url];\n    if (bezig != null) {\n'), reason: p);
        // Wie zich met voorrang aansluit bij een vraag die achteraan wachtte, trekt hem naar voren (21-12-2026).
        expect(s, contains('if (heeftVoorrang) _rij'), reason: p);
        expect(s, contains('.verhoog(url);\n      return bezig;\n    }'), reason: p);
        expect(s, contains('      _onderweg.remove(url);\n    }).ignore();'), reason: p);
      }
    });
  });

  // Saber, 21-12-2026: "Na 1 s, Discogs vult aan". De lijst verschijnt na Deezer en MusicBrainz als Discogs langer dan
  // [kDiscogsUitstel] wegblijft; wat Discogs daarna brengt, komt erbij zonder dat er iets verschuift.
  group('laat aanvullen', () {
    DiscoRelease regel(String titel, {RecordKind soort = RecordKind.album, String datum = '1990-01-01', String? mb}) =>
        DiscoRelease(
            title: titel,
            kind: soort,
            firstDate: datum,
            refs: {if (mb != null) DiscoSource.musicbrainz: CatalogRef.musicbrainzGroup(mb)});

    test('laatBij: alleen wat er nog niet staat, ook een single met de titel van een album', () {
      final vast = bevriesDiscografie([regel('Een'), regel('Twee', mb: 'g2')], zeefHoezen: false);
      final erbij = laatBij(vast, [
        regel('Een'),
        regel('Twee (Remastered)', mb: 'g2'),
        regel('Drie', datum: '1980-01-01'),
        regel('Een', soort: RecordKind.single),
      ]);
      expect([for (final r in erbij) plaatId(r)], [plaatId(regel('Drie')), plaatId(regel('Een', soort: RecordKind.single))]);
      expect(plaatId(regel('Een', soort: RecordKind.single)), isNot(plaatId(regel('Een'))));
    });

    test('laatAchteraan: wat al stond blijft op zijn plek, het nieuwe komt achteraan zijn blok', () {
      final oud = [regel('B', datum: '1990-01-01'), regel('D', datum: '2000-01-01')];
      final laat = regel('A', datum: '1970-01-01');
      final blokken = inBlokken([...oud, laat], DiscoSort.datumOud, const {});
      expect([for (final r in blokken.single.rijen) r.title], ['A', 'B', 'D'], reason: 'zonder aanvullen sorteert hij gewoon');
      final na = laatAchteraan(blokken, {plaatId(laat)});
      expect([for (final r in na.single.rijen) r.title], ['B', 'D', 'A']);
    });

    test('laatAchteraan: een blok met alleen late regels komt achteraan de pagina', () {
      final live = regel('Live!', soort: RecordKind.live);
      final blokken = inBlokken([regel('B'), live, regel('S', soort: RecordKind.single)], DiscoSort.datumOud, const {});
      final voor = [for (final b in blokken) b.soort];
      final na = [for (final b in laatAchteraan(blokken, {plaatId(live)})) b.soort];
      expect(na.last, RecordKind.live);
      expect(na.where((s) => s != RecordKind.live), voor.where((s) => s != RecordKind.live));
    });

    test('zonder late regels verandert er niets', () {
      final blokken = inBlokken([regel('B'), regel('A')], DiscoSort.datumOud, const {});
      expect(identical(laatAchteraan(blokken, const {}), blokken), isTrue);
    });
  });
}
