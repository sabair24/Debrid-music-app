/// Kerst hoort apart (Saber, 16-12-2026: "als het kerst is altijd naar kerst ongeacht, wat dit wil ik niet horen in de
/// zomer haha"). Zie lib/kerst.dart.
library;

import 'dart:io';

import 'package:debridmusic/aanbevolen.dart' show goedOmTeOntdekken;
import 'package:debridmusic/kerst.dart';
import 'package:debridmusic/radiosessie.dart';
import 'package:debridmusic/recommend.dart' show RecTrack;
import 'package:debridmusic/verzamelvoorstellen.dart';
import 'package:flutter_test/flutter_test.dart';

Gehaald _g(String titel, {String artiest = 'Michael Bublé'}) =>
    Gehaald.fromJson({'pad': 'D:/m/$titel.flac', 'artiest': artiest, 'titel': titel})!;

void main() {
  group('wat is een kerstnummer', () {
    test('DE KERN: alles wat in zijn bibliotheek kerst is, ook zonder het woord', () {
      for (final t in [
        'All I Want for Christmas Is You',
        'Last Christmas',
        'One Wish (for Christmas)',
        'Holly Jolly Christmas',
        'Merry Xmas Everybody',
        'Happy Holidays',
        'Home for the Holidays',
        'Jingle Bells',
        'Jingle Bell Rock',
        'Santa Baby',
        'Underneath the Tree',
        "Rockin' Around the Christmas Tree",
        'Santa Claus Is Comin’ to Town',
        'Petit Papa Noël',
        'Let It Snow! Let It Snow! Let It Snow!',
        'Wonderful Christmastime',
        'Stille Nacht',
        'O Holy Night',
        'Kerstmis Alleen',
        'Feliz Navidad',
        'Fairytale of New York',
        'Happy X-Mas (War Is Over)',
        'Stay (Christmas Version)',
      ]) {
        expect(isKerstnummer(t), isTrue, reason: t);
      }
    });

    test('wat er alleen op lijkt, blijft bij je gewone muziek', () {
      expect(
          isKerstnummer('Lady Marmalade (live From the Crazy Horse)',
              album: 'Christmas in Paris', genre: 'Christmas Music'),
          isFalse);
      expect(
          isKerstnummer('It Must Have Been Love',
              album: 'It Must Have Been Love (Christmas For The Broken Hearted)', genre: 'Pop'),
          isFalse);
      expect(isKerstnummer('It Must Have Been Love (Christmas for the Broken Hearted)'), isFalse);
      expect(isKerstnummer('Merry Christmas Mr. Lawrence'), isFalse);
      for (final t in [
        'Holiday',
        'Snow (Hey Oh)',
        'Santa Maria',
        'Tierra Santa',
        'Santa Monica',
        'Santa Fe',
        'Joy to the World',
        'My Favorite Things',
        'Snowman',
        'Natalie',
        'Silver Lining',
        'Midnight Train to Georgia',
        'Last Night a DJ Saved My Life',
      ]) {
        expect(isKerstnummer(t), isFalse, reason: t);
      }
      expect(isKerstnummer('Strange Fruit', album: 'The Billie Holiday Songbook', genre: 'Jazz'), isFalse);
      expect(isKerstnummer('This Is Halloween', album: 'The Nightmare Before Christmas', genre: 'Holiday'), isFalse);
    });

    test('album en genre zijn steun: samen genoeg, los alleen bij een titel die vaak kerst is', () {
      expect(isKerstnummer('Snowflake', album: 'Everyday Is Christmas', genre: 'Holiday'), isTrue);
      expect(isKerstnummer('Snowflake', album: 'Everyday Is Christmas', genre: 'Pop'), isFalse);
      expect(isKerstnummer('Snowman', album: 'Everyday Is Christmas', genre: 'Pop'), isTrue);
      expect(isKerstnummer("Baby, It's Cold Outside", genre: 'Christmas'), isTrue);
      expect(isKerstnummer("Baby, It's Cold Outside", album: 'Ella & Louis', genre: 'Vocal Jazz'), isFalse);
    });
  });

  group('waar het naartoe gaat', () {
    test('je eigen kerstverzameling, ook als ze anders heet; anders Kerstmuziek', () {
      expect(kerstVerzamelingUit(['Vocal jazz', 'Kerstmuziek']), 'Kerstmuziek');
      expect(kerstVerzamelingUit(['Christmas', 'kerstmuziek']), 'kerstmuziek');
      expect(kerstVerzamelingUit(['Vocal jazz', 'Kerst']), 'Kerst');
      expect(kerstVerzamelingUit(['Vocal jazz']), kKerstVerzameling);
      expect(isKerstVerzameling('Vocal jazz'), isFalse);
      expect(isKerstVerzameling(null), isFalse);
    });

    test('wat je van een radio houdt: kerst naar kerst, ook uit een radio voor Vocal jazz of je bibliotheek', () {
      kerstBestemming = () => 'Kerstmuziek';
      final jazz = RadioSessie(naam: 'Bublé', begonnenMs: 1, verzameling: 'Vocal jazz');
      expect(jazz.doelVan(_g('Holly Jolly Christmas')), 'Kerstmuziek');
      expect(jazz.doelVan(_g('Feeling Good')), 'Vocal jazz');
      final gewoon = RadioSessie(naam: 'Pop', begonnenMs: 1);
      expect(gewoon.doelVan(_g('Last Christmas')), 'Kerstmuziek');
      expect(gewoon.doelVan(_g('Haven’t Met You Yet')), isNull);
      // Een kerstradio houdt haar eigen naam, en wat je zelf koos bij Houden gaat voor.
      final kerst = RadioSessie(naam: 'Kerst', begonnenMs: 1, verzameling: 'Christmas');
      expect(kerst.doelVan(_g('Last Christmas')), 'Christmas');
      final g = _g('Last Christmas');
      gewoon.doelen[g.pad] = 'Feest';
      expect(gewoon.doelVan(g), 'Feest');
    });

    test('een voorstel van Claude neemt het kerstnummer van een artiest niet mee (Bublé in Vocal jazz)', () {
      final uit = voorstellenUit((
        verzamelingen: [
          for (final naam in ['Vocal jazz', 'Kerstmuziek'])
            (
              naam: naam,
              waarom: '',
              artiesten: [(artiest: 'Michael Bublé', twijfel: false, opmerking: '', nietDeze: <String>[])],
            ),
        ],
        correcties: const [],
      ), const [
        (id: 'a', artiest: 'Michael Bublé', titel: 'Feeling Good', genre: 'Jazz', jaar: 2005, single: false),
        (id: 'b', artiest: 'Michael Bublé', titel: 'Holly Jolly Christmas', genre: 'Jazz', jaar: 2011, single: true),
      ], nuMs: 1);
      expect([for (final n in uit.voorstellen.first.nummers) n.id], ['a']);
      expect([for (final n in uit.voorstellen.last.nummers) n.id], ['a', 'b'], reason: 'in Kerstmuziek hoort het wel');
    });
  });

  group('niet in de zomer', () {
    test('een gewone radio krijgt geen kerstnummer, een kerstradio wel', () {
      expect(kerstPast('All I Want for Christmas Is You', kerst: false), isFalse);
      expect(kerstPast('Santa Baby', kerst: false), isFalse);
      expect(kerstPast('All I Want for Christmas Is You', kerst: true), isTrue);
      expect(kerstPast('Hero', kerst: false), isTrue);
    });

    test('een zin die om kerst vraagt, ook zonder het woord — anders weerde een kerstradio zichzelf leeg', () {
      for (final z in [
        'kerstmuziek',
        'Christmas classics',
        'muziek voor de feestdagen',
        'holiday songs',
        'Let It Snow',
      ]) {
        expect(zinVraagtKerst(z), isTrue, reason: z);
      }
      for (final z in ['zomerse house', 'iets als Holiday van Madonna', 'vocal jazz', 'Billie Holiday', null]) {
        expect(zinVraagtKerst(z), isFalse, reason: z);
      }
    });

    test('de radio vraagt het bij het plan en in de keuring, vóór de vrijbrief voor de zaadartiest', () {
      // Welke radio over kerst gaat, moet elke aanroep van _radioplan zelf zeggen (`required bool kerst`).
      final bron = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(bron, contains('          kerstPast(r.title, album: r.album, kerst: kerst) &&\n'));
      final keur = bron.substring(bron.indexOf('Future<bool> keur(Radioplek p, {bool eigen = false}) async {'));
      expect(keur.indexOf('kerstPast('), greaterThan(0));
      expect(keur.indexOf('kerstPast('), lessThan(keur.indexOf('artiestSleutel(p.artiest) == artiestSleutel(artiest)')),
          reason: 'de zaadartiest zelf mag altijd door, en juist die heeft vaak een kerstplaat');
    });

    test('Aanbevolen en Ontdek: ook kersttitels zonder het woord pas vanaf half november', () {
      const t = RecTrack('Ariana Grande', 'Santa Tell Me', null, seconds: 200);
      expect(goedOmTeOntdekken(t, nu: DateTime(2026, 7, 1)), isFalse);
      expect(goedOmTeOntdekken(t, nu: DateTime(2026, 12, 1)), isTrue);
    });
  });
}
