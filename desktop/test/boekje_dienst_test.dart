import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/bron.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:flutter_test/flutter_test.dart';

/// Maakt op commando een boekje van vier bladzijden.
class NepMaker implements BoekjeMaker {
  final gemaakt = <String>[];
  Completer<void>? wacht;
  bool storing = false, leeg = false;

  @override
  Future<Boekje> maak(BoekjeVraag v, Directory map, {void Function(Boekje)? opStand, bool snel = false}) async {
    final al = await Boekje.lees(map);
    if (al != null && al.klaar && !al.verlopen(DateTime.now())) return al;
    gemaakt.add(v.album);
    if (storing) throw const BoekjeStoring('nep');
    if (leeg) {
      final b = Boekje.geen(DateTime.now());
      await b.schrijf(map);
      return b;
    }
    var b = Boekje(
        bladen: List.filled(4, (vol: 'a', gewoon: 'b', helft: Helft.heel)),
        breed: 1,
        bron: 'mb:x',
        klaar: false,
        gekeken: DateTime.now(),
        versie: 7);
    await b.schrijf(map);
    opStand?.call(b);
    await wacht?.future;
    for (var i = 0; i < 4; i++) {
      await Boekje.blad(map, i).writeAsBytes([i, 1, 2]);
      b = b.met(er: {...b.er, i}, scherp: {...b.er, i});
      opStand?.call(b);
    }
    b = b.met(klaar: true);
    await b.schrijf(map);
    return b;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class NepPc implements BoekjePc {
  Map<String, dynamic>? antwoord;
  bool weg = false;
  final bladen = <String>[];
  final opnieuw = <bool>[];

  @override
  Future<Map<String, dynamic>?> boekje(String albumId, {required bool openen, bool opnieuw = false}) async {
    this.opnieuw.add(opnieuw);
    return weg ? throw const SocketException('weg') : antwoord;
  }

  @override
  Future<Uint8List?> boekjeBlad(String albumId, int nr, {required bool klein}) async {
    if (weg) throw const SocketException('weg');
    bladen.add('$nr${klein ? 'k' : ''}');
    return Uint8List.fromList([nr, klein ? 9 : 8]);
  }
}

void main() {
  late Directory map;
  late NepMaker maker;
  setUp(() {
    map = Directory.systemTemp.createTempSync('boekje_dienst');
    maker = NepMaker();
  });
  tearDown(() => map.deleteSync(recursive: true));
  const v = BoekjeVraag(artiest: 'A', album: 'Een');

  group('op de pc', () {
    late BoekjeDienst d;
    setUp(() => d = BoekjeDienst(map: () => map, maker: maker));

    test('twee schermen tegelijk: één keer maken, allebei de stand', () async {
      final a = d.zorg(v, ''), b = d.zorg(v, '');
      await Future.wait([a, b]);
      expect(maker.gemaakt, ['Een']);
      expect(d.stand(v).value.boekje!.er.length, 4);
      expect(d.stand(v).value.bezig, isFalse);
    });

    test('de stand loopt mee terwijl er bladzijden bij komen', () async {
      final gezien = <int>[];
      d.stand(v).addListener(() => gezien.add(d.stand(v).value.boekje?.er.length ?? -1));
      await d.zorg(v, '');
      expect(gezien.toSet(), containsAll([-1, 0, 1, 2, 3, 4]));
    });

    test('een bladzijde komt van schijf, en wat er niet is geeft null', () async {
      await d.zorg(v, '');
      expect((await d.blad(v, '', 2))!.first, 2);
      expect(await d.blad(v, '', 9), isNull);
      expect(await d.blad(v, '', -1), isNull);
    });

    test('na een storing even niet opnieuw, tenzij je het zelf opent', () async {
      maker.storing = true;
      await d.zorg(v, '');
      expect(d.stand(v).value.storing, isTrue);
      await d.zorg(v, '');
      expect(maker.gemaakt.length, 1);
      await d.zorg(v, '', openen: true);
      expect(maker.gemaakt.length, 2);
      expect(d.stand(v).value.boekje, isNull);
    });

    test('kijken op schijf haalt niets op', () async {
      expect(await d.kijk(v), isNull);
      expect(maker.gemaakt, isEmpty);
      await d.zorg(v, '');
      final vers = BoekjeDienst(map: () => map, maker: maker);
      expect((await vers.kijk(v))!.er.length, 4);
      expect(vers.stand(v).value.boekje!.bestaat, isTrue);
    });
  });

  group('op een toestel', () {
    late NepPc pc;
    late BoekjeDienst d;
    var mobiel = false;
    setUp(() {
      mobiel = false;
      pc = NepPc()..antwoord = {'breed': 1, 'klaar': true, 'versie': 3, 'bladen': [3, 3, 0, 3]};
      d = BoekjeDienst(map: () => map, maker: maker, pc: () => pc, zuinig: () => mobiel);
    });

    test('de pc heeft het: niets zelf maken, elke bladzijde één keer halen', () async {
      await d.zorg(v, 'id');
      expect(maker.gemaakt, isEmpty);
      expect(d.stand(v).value.boekje!.bladen.length, 4);
      expect(await d.blad(v, 'id', 1), [1, 8]);
      expect(await d.blad(v, 'id', 1), [1, 8]);
      expect(await d.blad(v, 'id', 2), isNull, reason: 'een lege bladzijde vraag je niet');
      expect(pc.bladen, ['1']);
    });

    test('op mobiele data klein, en op wifi daarna alsnog groot', () async {
      mobiel = true;
      await d.zorg(v, 'id');
      expect(await d.blad(v, 'id', 1), [1, 9]);
      expect(await d.blad(v, 'id', 1), [1, 9]);
      mobiel = false;
      expect(await d.blad(v, 'id', 1), [1, 8]);
      mobiel = true;
      expect(await d.blad(v, 'id', 1), [1, 8], reason: 'de grote staat er al');
      expect(pc.bladen, ['1k', '1']);
    });

    test('een kopie die nog beter wordt, haalt hij straks opnieuw', () async {
      pc.antwoord = {'breed': 1, 'klaar': true, 'versie': 3, 'bladen': [2, 3]};
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 0);
      await d.blad(v, 'id', 0);
      expect(pc.bladen, ['0', '0']);
    });

    test('de pc zoekt nog: bezig, en vragen tot het er is', () async {
      final klaar = pc.antwoord;
      pc.antwoord = {'zoekt': true};
      d.vraagPauze = const Duration(milliseconds: 5);
      final f = d.zorg(v, 'id', openen: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(d.stand(v).value.bezig, isTrue);
      expect(d.stand(v).value.boekje, isNull);
      pc.antwoord = klaar;
      await f;
      expect(d.stand(v).value.boekje!.bestaat, isTrue);
      expect(maker.gemaakt, isEmpty);
    });

    test('het archief zwijgt op de pc: dat zeggen, en niet blijven vragen', () async {
      d.vraagPauze = const Duration(milliseconds: 2);
      pc.antwoord = {'storing': true};
      await d.zorg(v, 'id', openen: true);
      expect((d.stand(v).value.storing, d.stand(v).value.bezig), (true, false));
      expect(pc.opnieuw, [true], reason: 'wie het opent, laat de pc het nog eens proberen');
      expect(maker.gemaakt, isEmpty);
    });

    test('halverwege zwijgt het archief: wat er is blijft, en het vragen stopt', () async {
      d.vraagPauze = const Duration(milliseconds: 2);
      pc.antwoord = {'breed': 1, 'klaar': false, 'versie': 3, 'bladen': [3, 3, 0, 1], 'storing': true};
      await d.zorg(v, 'id', openen: true);
      expect(d.stand(v).value.boekje!.er, {0, 1});
      expect(d.stand(v).value.bezig, isFalse);
      expect(pc.opnieuw.length, 1);
    });

    test('alleen de eerste vraag laat de pc opnieuw beginnen', () async {
      d.vraagPauze = const Duration(milliseconds: 2);
      final klaar = pc.antwoord;
      pc.antwoord = {'zoekt': true};
      final f = d.zorg(v, 'id', openen: true);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      pc.antwoord = klaar;
      await f;
      expect(pc.opnieuw.first, isTrue);
      expect(pc.opnieuw.skip(1), everyElement(isFalse));
    });

    test('de pc is weg: zelf maken, en op mobiele data alleen als je het opent', () async {
      pc.weg = true;
      mobiel = true;
      await d.zorg(v, 'id');
      expect(maker.gemaakt, isEmpty);
      await d.zorg(v, 'id', openen: true);
      expect(maker.gemaakt, ['Een']);
      expect(await d.blad(v, 'id', 3), [3, 1, 2]);
    });

    test('een nieuw boekje op de pc: de oude bladzijden gaan weg', () async {
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 1);
      pc.antwoord = {'breed': 1, 'klaar': true, 'versie': 4, 'bladen': [3, 3]};
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 1);
      expect(pc.bladen, ['1', '1']);
    });

    test('zonder pc staat wat je al bekeek er nog', () async {
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 0);
      pc.weg = true;
      final vers = BoekjeDienst(map: () => map, maker: maker, pc: () => pc, zuinig: () => true);
      expect((await vers.kijk(v))!.bestaat, isTrue);
      expect(await vers.blad(v, 'id', 0), [0, 8]);
      expect(await vers.blad(v, 'id', 1), isNull);
    });
  });

  group('de veeg', () {
    test('alles één keer, wat er al is kost niets, en een storing stopt de ronde', () async {
      final d = BoekjeDienst(map: () => map, maker: maker);
      final vragen = [for (final a in ['x', 'y', 'z']) BoekjeVraag(artiest: 'A', album: a)];
      final veeg = BoekjeVeeg(dienst: d, vragen: () => vragen, mag: () => true, adem: Duration.zero);
      expect(await veeg.ronde(), (gemaakt: 3, geen: 0, over: 0));
      expect(await veeg.ronde(), (gemaakt: 0, geen: 0, over: 0));
      expect(maker.gemaakt.length, 3);
      maker.storing = true;
      vragen.addAll([for (var i = 0; i < 6; i++) BoekjeVraag(artiest: 'B', album: '$i')]);
      expect((await veeg.ronde()).over, 6);
      expect(maker.gemaakt.length, 3 + 3, reason: 'drie storingen op rij: het netwerk is weg');
    });

    test('stopt zodra het niet meer mag', () async {
      final d = BoekjeDienst(map: () => map, maker: maker..leeg = true);
      final vragen = [for (var i = 0; i < 5; i++) BoekjeVraag(artiest: 'A', album: '$i')];
      final veeg = BoekjeVeeg(dienst: d, vragen: () => vragen, mag: () => maker.gemaakt.length < 2, adem: Duration.zero);
      expect(await veeg.ronde(), (gemaakt: 0, geen: 2, over: 3));
    });
  });

  group('wat is een scan bij het archief', () {
    MbImage beeld(List<String> soorten, {bool voor = false, bool achter = false}) =>
        MbImage('https://x/1.jpg', 'k', 'g', soorten, voor, achter);
    test('voorkant, boekje, achterkant, cd en de rest', () {
      expect(ArchiefBron.soortVan(beeld(['Front', 'Booklet'], voor: true)), ScanSoort.voor);
      expect(ArchiefBron.soortVan(beeld(['Booklet'])), ScanSoort.boekje);
      expect(ArchiefBron.soortVan(beeld(['Booklet', 'Tray'])), ScanSoort.anders);
      expect(ArchiefBron.soortVan(beeld(['Booklet', 'Back'], achter: true)), ScanSoort.boekje);
      expect(ArchiefBron.soortVan(beeld(['Back', 'Spine'], achter: true)), ScanSoort.achter);
      expect(ArchiefBron.soortVan(beeld(['Medium'])), ScanSoort.cd);
      expect(ArchiefBron.soortVan(beeld(['Obi'])), ScanSoort.anders);
    });
    test('alleen cd-uitgaven', () {
      for (final f in ['CD', 'Enhanced CD', 'Hybrid SACD', 'HDCD', 'SHM-CD', 'CD + DVD-Video']) {
        expect(ArchiefBron.isCd(f), isTrue, reason: f);
      }
      for (final f in ['12" Vinyl', 'Digital Media', 'Cassette', 'File', '']) {
        expect(ArchiefBron.isCd(f), isFalse, reason: f);
      }
    });
    test('jouw persing eerst, dan de meeste scans', () {
      final l = ArchiefBron.rangschik([(id: 'a', eigen: false, aantal: 3), (id: 'b', eigen: false, aantal: 9), (id: 'c', eigen: true, aantal: 1)]);
      expect([for (final p in l) p.id], ['c', 'b', 'a']);
    });
  });
}
