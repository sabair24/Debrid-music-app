import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/bron.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:flutter_test/flutter_test.dart';

/// Maakt op commando een boekje van vier bladzijden.
class NepMaker implements BoekjeMaker {
  @override
  Future<bool> opInscanLijst(BoekjeVraag v) async => false;

  final gemaakt = <String>[];
  final haasten = <Haast?>[];
  Completer<void>? wacht;
  bool storing = false, leeg = false;

  /// Of er rustig gevraagd werd, bij het begin en na [wacht].
  final rustig = <bool>[];

  /// Alleen deze vragen storen.
  bool Function(BoekjeVraag v)? stoort;

  @override
  Future<Boekje> maak(BoekjeVraag v, Directory map, {void Function(Boekje)? opStand, Haast? haast}) async {
    haasten.add(haast);
    rustig.add(doetRustig);
    final al = await Boekje.lees(map);
    if (al != null && al.klaar && !al.verlopen(DateTime.now())) return al;
    gemaakt.add(v.album);
    if (storing || (stoort?.call(v) ?? false)) throw const BoekjeStoring('nep');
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
    if (wacht != null) rustig.add(doetRustig);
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
  Completer<void>? poort;
  final bladen = <String>[];
  final opnieuw = <bool>[], openen = <bool>[];

  @override
  Future<Map<String, dynamic>?> boekje(String albumId, {required bool openen, bool opnieuw = false}) async {
    this.opnieuw.add(opnieuw);
    this.openen.add(openen);
    return weg ? throw const SocketException('weg') : antwoord;
  }

  @override
  Future<Uint8List?> boekjeBlad(String albumId, int nr, {required bool klein}) async {
    if (weg) throw const SocketException('weg');
    bladen.add('$nr${klein ? 'k' : ''}');
    await poort?.future;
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

    test('openen terwijl het al stil loopt: wie het maakt hoort dat er iemand wacht', () async {
      maker.wacht = Completer();
      final stil = d.zorg(v, '', stil: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((maker.haasten.single!.kijkt, maker.haasten.single!.nu), (false, false));
      final open = d.zorg(v, '', openen: true);
      expect(maker.haasten.single!.nu, isTrue);
      maker.wacht!.complete();
      await Future.wait([stil, open]);
      expect(maker.gemaakt, ['Een'], reason: 'nog altijd één keer');
    });

    test('een knop is geen stil werk: die krijgt de lichte kopieën eerst', () async {
      await d.zorg(v, '');
      expect((maker.haasten.single!.kijkt, maker.haasten.single!.nu), (true, false));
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

    test('openen terwijl de knop nog rustig vraagt: de pc hoort het meteen', () async {
      pc.antwoord = {'zoekt': true};
      d.vraagPauze = const Duration(milliseconds: 500);
      final knop = d.zorg(v, 'id');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(pc.openen, [false]);
      final open = d.zorg(v, 'id', openen: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(pc.openen, [false, true], reason: 'niet eerst twee seconden wachten');
      expect(pc.opnieuw, [false, true]);
      pc.weg = true;
      await Future.wait([knop, open]);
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

    test('DE KERN: een bladzijde die op de pc scherper werd, komt opnieuw, en alleen die', () async {
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 0);
      await d.blad(v, 'id', 1);
      pc.antwoord = {...pc.antwoord!, 'helder': [1]};
      await d.zorg(v, 'id');
      expect(d.helder(d.stand(v).value.boekje!, 1), isTrue);
      await d.blad(v, 'id', 0);
      await d.blad(v, 'id', 1);
      await d.blad(v, 'id', 1);
      expect(pc.bladen, ['0', '1', '1']);
      // Zet je het op de pc uit, dan komt de scan terug.
      pc.antwoord = {...pc.antwoord!}..remove('helder');
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 1);
      expect(pc.bladen, ['0', '1', '1', '1']);
    });

    test('ook na een herstart weet hij wat hij al scherper heeft', () async {
      pc.antwoord = {...pc.antwoord!, 'helder': [1]};
      await d.zorg(v, 'id');
      await d.blad(v, 'id', 1);
      final vers = BoekjeDienst(map: () => map, maker: maker, pc: () => pc);
      await vers.zorg(v, 'id');
      await vers.blad(v, 'id', 1);
      expect(pc.bladen, ['1']);
    });

    test('zolang de pc eraan bezig is blijft een open boekje vragen, een knop niet', () async {
      d.vraagPauze = const Duration(milliseconds: 5);
      pc.antwoord = {...pc.antwoord!, 'verscherpt': true};
      await d.zorg(v, 'id');
      expect(pc.openen.length, 1);
      final open = d.zorg(v, 'id', openen: true);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(pc.openen.length, greaterThan(3));
      pc.antwoord = {...pc.antwoord!, 'helder': [0, 1]}..remove('verscherpt');
      await open;
      expect(d.stand(v).value.boekje!.helder, {0, 1});
    });

    test('een oude bladzijde die nog onderweg was, wordt niet bewaard als de scherpere', () async {
      await d.zorg(v, 'id');
      final poort = pc.poort = Completer<void>();
      final oud = d.blad(v, 'id', 1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      pc.antwoord = {...pc.antwoord!, 'helder': [1]};
      await d.zorg(v, 'id');
      poort.complete();
      await oud;
      pc.poort = null;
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

    // Saber, 01-01-2027: "Staat ook op…" op de Mac kreeg niets van MusicBrainz, want de pc vroeg er boekjes op vol tempo.
    test('de ronde vraagt rustig, tot je het boekje opent', () async {
      maker.wacht = Completer<void>();
      final d = BoekjeDienst(map: () => map, maker: maker);
      const v = BoekjeVraag(artiest: 'A', album: 'x');
      final veeg = BoekjeVeeg(dienst: d, vragen: () => const [v], mag: () => true, adem: Duration.zero);
      final klaar = veeg.ronde();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(maker.rustig, [true]);
      unawaited(d.zorg(v, 'id', openen: true));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      maker.wacht!.complete();
      await klaar;
      expect(maker.rustig.take(2), [true, false]);
      // Wie het meteen opent, wacht nooit.
      maker.rustig.clear();
      await d.zorg(const BoekjeVraag(artiest: 'A', album: 'y'), 'id', openen: true);
      expect(maker.rustig, everyElement(isFalse));
    });

    // Oudejaarsavond 2026: om 23:19 stopte de ronde met nog 935 albums te gaan, en de volgende begon pas zes uur later.
    test('DE KERN: na storingen gaat hij kort daarna verder, niet pas uren later', () async {
      final d = BoekjeDienst(map: () => map, maker: maker..storing = true);
      final vragen = [for (var i = 0; i < 8; i++) BoekjeVraag(artiest: 'A', album: '$i')];
      final regels = <String>[];
      final veeg = BoekjeVeeg(
          dienst: d,
          vragen: () => vragen,
          mag: () => true,
          adem: Duration.zero,
          weerNa: const Duration(milliseconds: 40),
          log: regels.add);
      expect((await veeg.ronde()).over, 8);
      expect(regels.single, 'boekjes: 0 klaargezet, 0 zonder boekje, 8 voor de volgende ronde (3 storingen op rij)');
      maker.storing = false;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      // De drie die faalden krijgen hun rust; de andere vijf zijn er.
      expect(maker.gemaakt.toSet().length, 8);
      expect(await Future.wait([for (final v in vragen.skip(3)) d.kijk(v)]), everyElement(isNotNull));
      veeg.stop();
    });

    test('albums die blijven storen houden de rest niet tegen', () async {
      final slecht = {'0', '1', '2', '3'};
      final d = BoekjeDienst(map: () => map, maker: maker..stoort = (v) => slecht.contains(v.album));
      final vragen = [for (var i = 0; i < 9; i++) BoekjeVraag(artiest: 'A', album: '$i')];
      final veeg = BoekjeVeeg(dienst: d, vragen: () => vragen, mag: () => true, adem: Duration.zero);
      expect(await veeg.ronde(), (gemaakt: 0, geen: 0, over: 9));
      expect(await veeg.ronde(), (gemaakt: 5, geen: 0, over: 4), reason: '3 faalt één keer, dan komen 4 tot 8');
    });

    test('klaar is klaar: dan begint er niets opnieuw', () async {
      final d = BoekjeDienst(map: () => map, maker: maker);
      var gevraagd = 0;
      final veeg = BoekjeVeeg(
          dienst: d,
          vragen: () {
            gevraagd++;
            return [BoekjeVraag(artiest: 'A', album: 'x')];
          },
          mag: () => true,
          adem: Duration.zero,
          weerNa: const Duration(milliseconds: 10));
      await veeg.ronde();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(gevraagd, 1);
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
      final l = ArchiefBron.rangschik([(id: 'a', eigen: false, aantal: 3, groep: 'g'), (id: 'b', eigen: false, aantal: 9, groep: 'g'), (id: 'c', eigen: true, aantal: 1, groep: 'g')]);
      expect([for (final p in l) p.id], ['c', 'b', 'a']);
    });
  });
}
