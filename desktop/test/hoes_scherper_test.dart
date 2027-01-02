/// De hoes die je al hebt, zo scherp als hij bestaat (Saber, 02-01-2027: "ik wil altijd de beste !!! de app moet dat
/// automatisch doen").
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artwork.dart' show hoesGelijkenisBuitenDeTekendraad;
import 'package:debridmusic/hoes_scherper.dart';
import 'package:debridmusic/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Een hoes die bij elk [zaad] anders is, op elke maat hetzelfde beeld.
Uint8List hoes(int zaad, int maat, {int rood = 0, int kwaliteit = 90}) {
  final im = img.Image(width: maat, height: maat);
  for (final p in im) {
    final x = p.x * 8 ~/ maat, y = p.y * 8 ~/ maat, v = (x * 37 + y * 91 + zaad * 53 + x * y * zaad * 17) % 200;
    p.setRgb((v + rood).clamp(0, 255), (v * 3 + zaad * 40) % 220, (v * 7 + zaad * 90) % 240);
  }
  return img.encodeJpg(im, quality: kwaliteit);
}

Album album(String artiest, String titel, Uint8List h) =>
    Album(titel, artiest, [])
      ..resolvedCover = h
      ..resolvedFrom = 'dz:1';

AppleAlbum apple(int id, String artiest, String titel) =>
    (id: id, artiest: artiest, titel: titel, hoes: 'https://is1-ssl.mzstatic.com/image/thumb/Music/$id.jpg/100x100bb.jpg');

void main() {
  group('wat Apple antwoordt', () {
    test('elk album met zijn hoes; een antwoord zonder hoes telt niet', () {
      final l = appleAlbums({
        'results': [
          {'collectionType': 'Album', 'collectionId': 7, 'artistName': 'Toto', 'collectionName': 'Toto IV', 'artworkUrl100': 'https://a/100x100bb.jpg'},
          {'collectionType': 'Album', 'collectionId': 8, 'artistName': 'Toto', 'collectionName': 'Zonder'},
        ],
      });
      expect(l.single, (id: 7, artiest: 'Toto', titel: 'Toto IV', hoes: 'https://a/100x100bb.jpg'));
      expect(appleAlbums(null), isEmpty);
      expect(appleAlbums({'results': 'stuk'}), isEmpty);
    });

    test('de hoes op elke maat', () {
      expect(appleHoes(apple(1, 'a', 'b').hoes, 2000), endsWith('/1.jpg/2000x2000bb.jpg'));
    });
  });

  group('wie er in aanmerking komt', () {
    List<int> ids(List<AppleAlbum> l, String artiest, String titel) => [for (final x in appleKandidaten(l, artiest, titel)) x.id];

    test('dezelfde naam eerst, een uitgebreide uitgave daarna', () {
      final l = [apple(1, 'Anastacia', 'Freak of Nature (Deluxe)'), apple(2, 'Anastacia', 'Freak of Nature'), apple(3, 'Anastacia', 'Resurrection')];
      expect(ids(l, 'Anastacia', 'Freak Of Nature'), [2, 1]);
      expect(ids(l, 'Anastacia', 'Freak of Nature (Deluxe)').first, 1);
    });

    test('een ander met een album van dezelfde naam niet', () {
      expect(ids([apple(1, 'Iemand Anders', 'Greatest Hits'), apple(2, 'Queen', 'Greatest Hits')], 'Queen', 'Greatest Hits'), [2]);
    });

    test('samen met een ander wel, in elke volgorde', () {
      expect(ids([apple(1, 'Macklemore & Ryan Lewis', 'The Heist')], 'Macklemore', 'The Heist'), [1]);
      expect(ids([apple(1, 'Lady Gaga', 'Joanne')], 'Lady Gaga feat. Iemand', 'Joanne'), [1]);
    });

    test('hoogstens vijf: elk beeld kost een vraag', () {
      expect(ids([for (var i = 0; i < 9; i++) apple(i, 'Queen', 'Hits')], 'Queen', 'Hits').length, 5);
    });
  });

  group('is het hetzelfde beeld?', () {
    test('groter of kleiner, harder samengeperst: ja', () {
      expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), hoes(3, 300, kwaliteit: 50))), isTrue);
    });

    test('een andere hoes: nee', () => expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), hoes(4, 300))), isFalse));

    // MAYHEM heeft dezelfde foto in zwart-wit en in kleur.
    test('dezelfde foto in een andere kleur: nee', () {
      final grijs = img.encodeJpg(img.grayscale(img.decodeJpg(hoes(3, 300))!));
      expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), grijs)), isFalse);
    });

    test('dezelfde foto met een balk of sticker erop: nee', () {
      final im = img.decodeJpg(hoes(3, 300))!;
      img.fillRect(im, x1: 0, y1: 240, x2: 299, y2: 299, color: img.ColorRgb8(255, 255, 255));
      expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), img.encodeJpg(im))), isFalse);
    });

    // Jessy, The Ultimate: dezelfde foto, met "limited edition" eronder.
    test('dezelfde foto met een klein opschrift erbij: nee', () {
      final im = img.decodeJpg(hoes(3, 300))!;
      for (var i = 0; i < 8; i++) {
        img.fillRect(im, x1: 150 + i * 14, y1: 262, x2: 158 + i * 14, y2: 276, color: img.ColorRgb8(250, 250, 250));
      }
      expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), img.encodeJpg(im))), isFalse);
    });

    test('een klein stickertje: op het hele beeld amper te zien, in dat ene vakje wel', () {
      final im = img.decodeJpg(hoes(3, 600))!;
      img.fillRect(im, x1: 20, y1: 20, x2: 58, y2: 58, color: img.ColorRgb8(255, 255, 255));
      final g = hoesGelijkenis(hoes(3, 600), img.encodeJpg(im))!;
      expect((g.tekening >= .99, g.kleur <= 12), (true, true), reason: '$g');
      expect(zelfdeBeeld(g), isFalse, reason: '$g');
    });

    test('dezelfde scan, een tikje lichter: ja', () {
      final im = img.adjustColor(img.decodeJpg(hoes(3, 300))!, brightness: 1.03);
      expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 600), img.encodeJpg(im))), isTrue);
    });

    test('zoals de pc het doet, naast de tekendraad: hetzelfde antwoord', () async {
      expect(await hoesGelijkenisBuitenDeTekendraad(hoes(3, 600), hoes(3, 300)), hoesGelijkenis(hoes(3, 600), hoes(3, 300)));
    });

    test('wat geen beeld is, is niets', () => expect(zelfdeBeeld(hoesGelijkenis(hoes(3, 300), Uint8List(300))), isFalse));
  });

  group('de ronde', () {
    late Directory map;
    late Map<String, Uint8List> net;
    late List<AppleAlbum>? antwoord;
    late List<String> gevraagd, gehaald, log;
    late List<(String, int, String)> genomen;
    late DateTime nu;
    late List<Album> albums;
    setUp(() {
      map = Directory.systemTemp.createTempSync('scherp');
      net = {};
      antwoord = [];
      (gevraagd, gehaald, log, genomen) = ([], [], [], []);
      nu = DateTime(2027, 1, 2);
      albums = [];
    });
    tearDown(() => map.deleteSync(recursive: true));

    void bijApple(int id, String artiest, String titel, int zaad, int groot) {
      antwoord!.add(apple(id, artiest, titel));
      net[appleHoes(antwoord!.last.hoes, 300)] = hoes(zaad, 300);
      net[appleHoes(antwoord!.last.hoes, kHoesTot)] = hoes(zaad, groot);
    }

    HoesScherper scherper({bool Function()? mag}) => HoesScherper(
          albums: () => albums,
          zoek: (v) async {
            gevraagd.add(v);
            return antwoord;
          },
          haal: (u) async {
            gehaald.add(u);
            return net[u];
          },
          neem: (a, b, bron) async {
            genomen.add((a.title, b.length, bron));
            a.resolvedCover = b;
          },
          zet: (a, b) async => a.correctedCover = b,
          map: () => map.path,
          mag: mag,
          adem: Duration.zero,
          klok: () => nu,
          log: log.add,
        );

    test('DE KERN: dezelfde hoes, groter', () async {
      albums = [album('Ed Sheeran', 'Divide', hoes(3, 700))];
      bijApple(9, 'Ed Sheeran', 'Divide', 3, 1600);
      expect(await scherper().ronde(), (beter: 1, gezien: 1, over: 0));
      expect(genomen.single, ('Divide', hoes(3, 1600).length, 'ap:9'));
      expect(log.join(), contains('700 → 1600'));
    });

    test('een andere hoes nooit, ook niet als die veel groter is', () async {
      albums = [album('Lady Gaga', 'MAYHEM', hoes(3, 700))];
      bijApple(9, 'Lady Gaga', 'MAYHEM', 4, 1600);
      expect((await scherper().ronde()).beter, 0);
      expect(genomen, isEmpty);
    });

    test('van drie uitgaven die met jouw hoes', () async {
      albums = [album('Lady Gaga', 'MAYHEM', hoes(3, 700))];
      bijApple(1, 'Lady Gaga', 'MAYHEM', 4, 1600);
      bijApple(2, 'Lady Gaga', 'MAYHEM', 3, 1600);
      bijApple(3, 'Lady Gaga', 'MAYHEM', 5, 1600);
      await scherper().ronde();
      expect(genomen.single.$3, 'ap:2');
    });

    test('amper groter is geen ruil waard', () async {
      albums = [album('Cascada', 'Everytime', hoes(3, 1200))];
      bijApple(9, 'Cascada', 'Everytime', 3, 1300);
      expect((await scherper().ronde()).beter, 0);
    });

    test('is je hoes al groot, dan wordt er niets gevraagd', () async {
      albums = [album('Queen', 'Jazz', hoes(3, kHoesKlaar))];
      await scherper().ronde();
      expect(gevraagd, isEmpty);
    });

    test('de kleinste hoes eerst', () async {
      albums = [album('A', 'Groot', hoes(1, 1200)), album('B', 'Klein', hoes(2, 300)), album('C', 'Midden', hoes(3, 600))];
      await scherper().ronde();
      expect(gevraagd, ['B Klein', 'C Midden', 'A Groot']);
    });

    test('wat nagekeken is, blijft dat na een herstart; een andere hoes is een nieuwe vraag', () async {
      albums = [album('Queen', 'Jazz', hoes(3, 700))];
      await scherper().ronde();
      await scherper().ronde();
      expect(gevraagd.length, 1);
      albums = [album('Queen', 'Jazz', hoes(4, 700))];
      await scherper().ronde();
      expect(gevraagd.length, 2);
      nu = nu.add(const Duration(days: 181));
      await scherper().ronde();
      expect(gevraagd.length, 3, reason: 'na een half jaar nog eens');
    });

    test('zet je de oude hoes terug, dan blijft die; een ander album met diezelfde hoes wordt wel scherper', () async {
      final was = hoes(3, 700);
      albums = [album('Queen', 'Jazz', was)];
      bijApple(9, 'Queen', 'Jazz', 3, 1600);
      expect((await scherper().ronde()).beter, 1);
      albums = [album('Queen', 'Jazz', was), album('Queen', 'Jazz (Deluxe)', was)];
      expect(await scherper().ronde(), (beter: 1, gezien: 1, over: 0));
      expect(albums.first.cover, was);
      nu = nu.add(const Duration(days: 181));
      await scherper().ronde();
      expect(albums.first.cover, was, reason: 'jouw keuze, ook na een half jaar');
    });

    test('wordt de app midden in een ronde afgesloten, dan blijft bewaard wat al scherper was', () async {
      albums = [album('Queen', 'Jazz', hoes(3, 700))];
      bijApple(9, 'Queen', 'Jazz', 3, 1600);
      final s = HoesScherper(
          albums: () => [...albums, album('Queen', 'Hits', hoes(4, 800))],
          zoek: (v) async {
            if (!v.contains('Jazz')) {
              HoesScherper.vergeetVoorToets();
              await scherper().lees();
              expect(HoesScherper.eerderVan(hoesMerkVan(hoes(3, 1600))), isNotEmpty);
            }
            return antwoord;
          },
          haal: (u) async => net[u],
          neem: (a, b, _) async => a.resolvedCover = b,
          zet: (a, b) async => a.correctedCover = b,
          map: () => map.path,
          adem: Duration.zero);
      expect((await s.ronde()).gezien, 2);
    });

    test('zwijgt Apple, dan stopt de ronde, en telt niets als nagekeken', () async {
      albums = [for (var i = 0; i < 9; i++) album('Queen', 'Jazz $i', hoes(i, 300))];
      antwoord = null;
      expect(await scherper().ronde(), (beter: 0, gezien: 0, over: 9));
      expect(gevraagd.length, 3);
      antwoord = [];
      expect((await scherper().ronde()).gezien, 9);
    });

    test('komt het grote beeld niet binnen, dan een volgende keer', () async {
      albums = [album('Queen', 'Jazz', hoes(3, 700))];
      bijApple(9, 'Queen', 'Jazz', 3, 1600);
      net.remove(appleHoes(antwoord!.last.hoes, kHoesTot));
      expect(await scherper().ronde(), (beter: 0, gezien: 0, over: 1));
    });

    test('wordt de bibliotheek nagekeken, dan wacht hij', () async {
      albums = [album('Queen', 'Jazz', hoes(3, 700)), album('Queen', 'Hits', hoes(4, 700))];
      expect((await scherper(mag: () => gevraagd.isEmpty).ronde()).over, 1);
    });

    test('jouw oude hoes blijft bewaard, en de muziekbestanden weten dat het hetzelfde beeld is', () async {
      final was = hoes(3, 700);
      albums = [album('Queen', 'Jazz', was)];
      bijApple(9, 'Queen', 'Jazz', 3, 1600);
      final s = scherper();
      await s.ronde();
      final oud = Directory('${map.path}/hoes_kleiner').listSync().single as File;
      expect(oud.readAsBytesSync(), was);
      expect(HoesScherper.eerderVan(hoesMerkVan(hoes(3, 1600))), {hoesMerkVan(was)});
      HoesScherper.vergeetVoorToets();
      await scherper().lees();
      expect(HoesScherper.eerderVan(hoesMerkVan(hoes(3, 1600))), {hoesMerkVan(was)}, reason: 'ook na een herstart');
    });

    test('een kapot geheugen is een leeg geheugen', () async {
      File('${map.path}/hoes_scherper.json').writeAsStringSync('{stuk');
      albums = [album('Queen', 'Jazz', hoes(3, 700))];
      expect((await scherper().ronde()).gezien, 1);
      expect(jsonDecode(File('${map.path}/hoes_scherper.json').readAsStringSync()), isA<Map>());
    });
  });
}
