/// Jouw smaak: hoe zwaar een artiest weegt (Saber, 23-12-2026). Zelf kiezen, duimen en veel nummers tellen zwaar; uitluisteren en
/// vroeger licht; wegdrukken en hoe lang geleden niet. En het mag nooit smaller worden: *"ik hoor heel veel variatie in genres"*.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/aanbevolen.dart';
import 'package:debridmusic/artiest_tags.dart' show kTaggroepen;
import 'package:debridmusic/nieuwe_releases.dart';
import 'package:debridmusic/ontdek.dart';
import 'package:debridmusic/ontdekvraag.dart';
import 'package:debridmusic/organize.dart' show artistKey;
import 'package:debridmusic/recommend.dart' show RecTrack;
import 'package:debridmusic/radiostijl.dart' show Stijlfamilie;
import 'package:debridmusic/smaak.dart';

OntdekEigen _e(String a, String t, {int beurten = 0, bool groen = false, bool fav = false, String? genre, int? jaar}) => (
      artiest: a,
      album: '',
      titel: t,
      genre: genre,
      jaar: jaar,
      beurten: beurten,
      laatstMs: 0,
      groen: groen,
      favoriet: fav,
    );

RecTrack _r(String a, String t) => RecTrack(a, t, null, album: 'P', albumId: 1, seconds: 200, rank: 5, artistId: 9);

void main() {
  group('het gewicht', () {
    test('één keer zelf gekozen of één hartje weegt meer dan tien keer uitluisteren', () {
      final basis = smaakGewicht(nummers: 5);
      final gehoord = smaakGewicht(nummers: 5, beurten: 10) - basis;
      expect(smaakGewicht(nummers: 5, zelf: 1) - basis, greaterThan(gehoord));
      expect(smaakGewicht(nummers: 5, geliefd: 1) - basis, greaterThan(gehoord));
    });

    test('veel nummers weegt zwaarder dan veel beurten door Shuffle', () {
      expect(smaakGewicht(nummers: 60, beurten: 60), greaterThan(smaakGewicht(nummers: 6, beurten: 600)));
    });

    test('niets vervaagt: wat je vroeger draaide telt als wat je nu draait', () {
      expect(smaakGewicht(nummers: 3, vroeger: 40), smaakGewicht(nummers: 3, beurten: 40));
      const oud = EigenArtiest(naam: 'A', nummers: 3, beurten: 40, laatstMs: 1);
      final vers = EigenArtiest(naam: 'A', nummers: 3, beurten: 40, laatstMs: DateTime.now().millisecondsSinceEpoch);
      expect(relevantie(oud), relevantie(vers));
    });

    test('meer, minder en niet gebruiken', () {
      final g = smaakGewicht(nummers: 10);
      expect(smaakGewicht(nummers: 10, factor: Sturing.meer.factor), g * 1.5);
      expect(smaakGewicht(nummers: 10, factor: Sturing.minder.factor), g * .5);
      expect(smaakGewicht(nummers: 10, factor: Sturing.niet.factor), 0);
    });
  });

  group('je artiesten met hun gewicht', () {
    final smaak = SmaakGegevens(
      zelf: {artistKey('Stromae'): 4},
      vroeger: {artistKey('Tracy Chapman'): 60},
      artiesten: {artistKey('Khaled'): Sturing.niet, artistKey('Clouseau'): Sturing.meer},
      hoeken: {'Nederlandstalig': Sturing.minder, 'Rock': Sturing.niet},
      tags: (a) => a == 'Clouseau' || a == 'K3' ? ['nederlandstalig'] : const [],
    );
    final uit = {
      for (final a in eigenArtiesten([
        const EigenNummer(artiest: 'Stromae', album: '', titel: 'Papaoutai', genre: 'Pop'),
        const EigenNummer(artiest: 'Stromae feat. Lorde', album: '', titel: 'Meltdown', genre: 'Pop', geliefd: true),
        const EigenNummer(artiest: 'Tracy Chapman', album: '', titel: 'Fast Car', genre: 'Folk'),
        const EigenNummer(artiest: 'Khaled', album: '', titel: 'Aïcha', genre: 'Raï'),
        const EigenNummer(artiest: 'Clouseau', album: '', titel: 'Daar gaat ze', genre: 'Pop'),
        const EigenNummer(artiest: 'K3', album: '', titel: 'Heyah mama', genre: 'Pop'),
        const EigenNummer(artiest: 'U2', album: '', titel: 'One', genre: 'Rock'),
      ], smaak: smaak))
        a.naam: a,
    };

    test('zelf gekozen, duimen en vroeger komen bij de juiste artiest, gasten bij de hoofdartiest', () {
      expect((uit['Stromae']!.zelf, uit['Stromae']!.geliefd, uit['Stromae']!.nummers), (4, 1, 2));
      expect(uit['Tracy Chapman']!.vroeger, 60);
      expect(uit['Stromae']!.hoek, 'popsoul');
      expect(uit['Clouseau']!.hoek, 'Nederlandstalig');
    });

    test('wat je over de artiest zei, gaat voor wat je over zijn genre of taal zei', () {
      expect(uit['Clouseau']!.factor, 1.5);
      expect(uit['K3']!.factor, .5);
      expect(uit['U2']!.factor, 0);
      expect(uit['Tracy Chapman']!.factor, 1);
    });

    test('"niet gebruiken" is geen bron voor nieuwe releases, Aanbevolen of Ontdek', () {
      expect(relevanteArtiesten(uit.values.toList()).map((a) => a.naam), isNot(contains('Khaled')));
      expect(kiesZaden(uit.values.toList(), aantal: 20, poel: 20).map((z) => z.naam),
          isNot(anyElement(isIn(['Khaled', 'U2']))));
    });
  });

  group('nooit smaller', () {
    test('Ontdek: elke hoek houdt zijn zaden, en een zwaar genre slokt de rest niet op', () {
      final alle = [
        for (var i = 0; i < 30; i++) OntdekArtiest(naam: 'P$i', gewicht: 20, hoek: 'popsoul', nummers: 40),
        for (var i = 0; i < 5; i++) OntdekArtiest(naam: 'F$i', gewicht: 2, hoek: 'Frans', nummers: 20),
        for (var i = 0; i < 5; i++) OntdekArtiest(naam: 'D$i', gewicht: 2, hoek: 'dans', nummers: 30),
      ];
      final z = kiesOntdekZaden(alle, toeval: math.Random(4));
      expect(z.map((a) => a.hoek).toSet(), {'popsoul', 'Frans', 'dans'});
    });

    test('een hoek op "meer" krijgt meer zaden, op "niet" geen', () {
      List<OntdekArtiest> met(double factor) => [
            for (var i = 0; i < 30; i++) OntdekArtiest(naam: 'P$i', gewicht: 9, hoek: 'popsoul', nummers: 10),
            for (var i = 0; i < 30; i++)
              OntdekArtiest(naam: 'R$i', gewicht: 9 * factor, hoek: 'rock', nummers: 10, hoekFactor: factor),
          ];
      int rock(double f) => kiesOntdekZaden(met(f), toeval: math.Random(4)).where((a) => a.hoek == 'rock').length;
      expect(rock(1.5), greaterThan(rock(1)));
      expect(rock(.5), lessThan(rock(1)));
      expect(rock(0), 0);
    });

    test('van vroeger wordt vaker getrokken: "zeker van vroeger"', () {
      final alle = [
        for (var i = 0; i < 100; i++) ...[
          OntdekArtiest(naam: 'A$i oud', gewicht: 5, hoek: 'popsoul', nummers: 5, jaar: 1984),
          OntdekArtiest(naam: 'A$i nieuw', gewicht: 5, hoek: 'popsoul', nummers: 5, jaar: 2015),
        ],
      ];
      var oud = 0, nieuw = 0;
      for (var zaad = 0; zaad < 40; zaad++) {
        for (final a in kiesOntdekZaden(alle, toeval: math.Random(zaad))) {
          a.jaar == 1984 ? oud++ : nieuw++;
        }
      }
      expect(oud, greaterThan(nieuw * 1.2));
      expect(nieuw, greaterThan(oud * .4), reason: 'en van nu blijft er ook bij');
      expect(const OntdekArtiest(naam: 'x', gewicht: 5, hoek: 'rock').trekGewicht, 5, reason: 'zonder jaar: gewoon');
    });

    test('de vraag aan Claude: alle genres, en vooral van vroeger', () {
      final ns = [
        _e('Janet Jackson', 'A', genre: 'R&B', jaar: 1993, fav: true),
        _e('U2', 'B', genre: 'Rock', jaar: 1987),
      ];
      final smaak = SmaakGegevens(zelf: {artistKey('Janet Jackson'): 3}, hoeken: {'Rock': Sturing.niet});
      final p = ontdekProfiel(ns, ontdekArtiesten(ns, smaak: smaak), zelf: smaak.zelf);
      expect(p.zwaarst, ['Janet Jackson']);
      expect(p.zelf, ['Janet Jackson']);
      expect(p.hoeken.keys, isNot(contains('Rock')), reason: 'rock staat op "niet gebruiken"');
      final v = ontdekPrompt(p);
      expect(v, contains('minstens de helft komt uit de jaren 70, 80 en 90'));
      expect(v, contains('verdeel over alle hoeken'));
      expect(v, contains('zelf opzoekt: Janet Jackson'));
    });
  });

  group('"niet gebruiken" geldt ook voor wat er al ligt', () {
    late Directory map;
    setUp(() => map = Directory.systemTemp.createTempSync('dm_smaak_'));
    tearDown(() => map.deleteSync(recursive: true));

    test('Ontdek en Aanbevolen: meteen weg, en meteen terug', () async {
      final niet = <String>{};
      final o = OntdekVoorJou(
        artiesten: (_) => const [OntdekArtiest(naam: 'E', gewicht: 5, hoek: 'rock', nummers: 5)],
        heb: (_, __) => false,
        niet: () => niet,
        bestand: File('${map.path}/ontdek.json'),
        wegBestand: File('${map.path}/weg.json'),
        deezer: (_) async => [
          OntdekNummer(_r('Khaled', 'Didi'), bron: Ontdekbron.deezer),
          OntdekNummer(_r('Sade', 'Smooth Operator'), bron: Ontdekbron.deezer),
        ],
      );
      await o.ververs();
      final a = AanbevolenVoorJou(
        zoeker: (_, __) async => [_r('Khaled', 'Didi'), _r('Sade', 'Smooth Operator')],
        artiesten: () => const [EigenArtiest(naam: 'E', nummers: 5)],
        bezit: () => {},
        niet: () => niet,
        bestand: File('${map.path}/aanbevolen.json'),
      );
      await a.ververs();
      List<String> ontdek() => [for (final n in o.zichtbaar) n.nummer.artist];
      List<String> aanb() => [for (final t in a.lijst!.nummers) t.artist];
      expect(ontdek(), unorderedEquals(['Khaled', 'Sade']));
      expect(aanb(), unorderedEquals(['Khaled', 'Sade']));
      niet.add(artistKey('Khaled'));
      expect(ontdek(), ['Sade']);
      expect(aanb(), ['Sade']);
      niet.clear();
      expect(aanb(), unorderedEquals(['Khaled', 'Sade']));
    });
  });

  group('van wie koos je iets', () {
    test('de aangetikte plek; bovenaan alleen als de hele rij van één artiest is', () {
      expect(gekozenArtiest(['A', 'B', 'C'], 1), 'B');
      expect(gekozenArtiest(['A', 'B', 'C'], 0), isNull, reason: '"Speel alles" van een afspeellijst');
      expect(gekozenArtiest(['A', 'B'], -1), isNull, reason: 'Shuffle alles');
      expect(gekozenArtiest(['Sade'], 0), 'Sade');
      expect(gekozenArtiest(['Stromae', 'Stromae feat. Lorde'], -1), 'Stromae', reason: 'de shuffle van een artiest');
      expect(gekozenArtiest([], 0), isNull);
      expect(gekozenArtiest(['A'], 5), isNull);
      expect(gekozenArtiest([''], 0), isNull);
    });
  });

  test('de reden in gewone woorden', () {
    expect(smaakReden(nummers: 75, zelf: 3, geliefd: 1, vroeger: 424),
        '75 nummers · 3 keer zelf gekozen · 1 hartje of duim · vroeger 424 keer gedraaid');
    expect(smaakReden(nummers: 1, zelf: 1, geliefd: 2), '1 nummer · 1 keer zelf gekozen · 2 hartjes en duimen');
  });

  test('elk genre staat er één keer: uit de tags of uit de bestanden, het is dezelfde hoek', () {
    // Sabers bibliotheek, 23-12-2026: "Rock", "Hip-hop" en "Jazz" stonden er twee keer.
    for (final (tag, genre) in [('rock', 'Rock'), ('hip-hop', 'Hip-Hop'), ('jazz', 'Jazz'), ('reggae', 'Reggae')]) {
      expect(hoekVan(const [], [genre]), hoekVan([tag], [genre]), reason: genre);
    }
    expect(hoekVan(const [], ['Latin']), 'Spaans en Latijns');
    // En geen twee hoeken met dezelfde naam op het scherm.
    final hoeken = {
      for (final f in Stijlfamilie.values) hoekVan(const [], [_genreVan[f]]),
      for (final g in kTaggroepen) g.naam,
    };
    final namen = [for (final h in hoeken) hoekNaam(h)];
    expect(namen.toSet().length, namen.length, reason: '$namen');
  });
}

const _genreVan = {
  Stijlfamilie.dans: 'Dance',
  Stijlfamilie.popsoul: 'Pop',
  Stijlfamilie.rock: 'Rock',
  Stijlfamilie.hiphop: 'Hip-Hop',
  Stijlfamilie.schlager: 'Schlager',
  Stijlfamilie.latin: 'Latin',
  Stijlfamilie.jazz: 'Jazz',
  Stijlfamilie.klassiek: 'Classical',
  Stijlfamilie.country: 'Country',
  Stijlfamilie.reggae: 'Reggae',
};
