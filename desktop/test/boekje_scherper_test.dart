import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/boekje/verscherpen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List beeld(int hoog, {int tint = 90}) =>
    img.encodeJpg(img.fill(img.Image(width: hoog, height: hoog), color: img.ColorRgb8(tint, 60, 40)), quality: 60);

final klein = beeld(300), groot = beeld(1000);

/// Maakt een boekje van [bladen]; null is een lege bladzijde.
class NepMaker implements BoekjeMaker {
  @override
  Future<bool> opInscanLijst(BoekjeVraag v) async => false;

  /// Er bestaat niets scherpers.
  @override
  Future<Boekje> kies(BoekjeVraag v) async => Boekje.geen(DateTime.now());

  List<Uint8List?> bladen = [klein, klein, klein, klein, klein, klein];
  final gemaakt = <String>[], opnieuwGemaakt = <String>[];
  bool stoort = false;

  /// Of wat er opnieuw uitkomt nog eens nagekeken moet worden.
  bool lager = false;
  String uit = 'mb:x';

  /// Wat er na een nieuwe keuze uitkomt.
  List<Uint8List?>? daarna;

  Future<Boekje> _zet(Directory map, List<Uint8List?> l, int versie) async {
    final er = {for (final (i, b) in l.indexed) if (b != null) i};
    final b = Boekje(
        bladen: [for (final (i, b) in l.indexed) b == null ? null : (vol: 'v$i', gewoon: 'g$i', helft: Helft.heel)],
        breed: 1,
        bron: uit,
        klaar: true,
        gekeken: DateTime.now(),
        versie: versie,
        er: er,
        scherp: er);
    await b.schrijf(map);
    for (final i in er) {
      await Boekje.blad(map, i).writeAsBytes(l[i]!);
    }
    return b;
  }

  @override
  Future<Boekje> maak(BoekjeVraag v, Directory map, {void Function(Boekje)? opStand, Haast? haast}) async {
    final al = await Boekje.lees(map);
    if (al != null) return al;
    gemaakt.add(v.album);
    return _zet(map, bladen, 7);
  }

  @override
  Future<Boekje> opnieuw(BoekjeVraag v, Directory map,
      {required Boekje oud, required Directory oudMap, Boekje? met, bool vers = false}) async {
    opnieuwGemaakt.add(v.album);
    if (met != null) uit = met.bron;
    if (stoort) throw const BoekjeStoring('nep');
    final d = daarna;
    if (d == null) return Boekje.geen(DateTime.now());
    final b = await _zet(map, d, 8);
    if (!lager) return b;
    final l = b.met(regel: kSamenRegel);
    await l.schrijf(map);
    return l;
  }

  /// Van welke albums er een digitaal boekje is.
  final digitale = <String>{};
  final digitaalGevraagd = <String>[];
  bool digitaalStoort = false;
  @override
  Future<Boekje?> digitaal(BoekjeVraag v) async {
    digitaalGevraagd.add(v.album);
    if (digitaalStoort) throw const BoekjeStoring('nep');
    if (!digitale.contains(v.album)) return null;
    return Boekje(bladen: const [], breed: 1.33, bron: 'pdf:x', klaar: false, gekeken: DateTime.now(), versie: 9);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Directory map;
  late NepMaker maker;
  final groepen = <List<String>>[];
  var motor = true, aan = true;
  Completer<void>? wacht;
  final lukt = <String, bool>{};
  final scherp = Uint8List.fromList([...klein, 1, 2, 3]);

  Future<List<bool>?> nepScherp(List<({File van, File naar})> l) async {
    String map(File f) => f.parent.path.split(RegExp(r'[\\/]')).last.substring(0, 4);
    groepen.add([for (final b in l) '${map(b.van)}/${b.van.uri.pathSegments.last}']);
    await wacht?.future;
    if (!motor) return null;
    return [
      for (final b in l)
        await () async {
          if (lukt[b.van.uri.pathSegments.last] == false) return false;
          await b.naar.writeAsBytes(scherp);
          return true;
        }(),
    ];
  }

  BoekjeDienst dienst({Verscherper? v}) =>
      BoekjeDienst(map: () => map, maker: maker, verscherp: v ?? nepScherp, scherpAan: () => aan);

  setUp(() {
    map = Directory.systemTemp.createTempSync('boekje_scherper');
    maker = NepMaker();
    groepen.clear();
    lukt.clear();
    motor = aan = true;
    wacht = null;
  });
  tearDown(() => map.deleteSync(recursive: true));
  const v = BoekjeVraag(artiest: 'A', album: 'Een'), w = BoekjeVraag(artiest: 'A', album: 'Twee');
  String kort(BoekjeVraag v) => v.sleutel.substring(0, 4);
  File origineel(BoekjeVraag v, int nr) => Boekje.blad(Directory('${map.path}/${v.sleutel}'), nr);

  Future<void> tot(bool Function() klaar) async {
    for (var i = 0; i < 200 && !klaar(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(klaar(), isTrue, reason: 'na een seconde nog niet');
  }

  group('kleine bladzijden', () {
    test('DE KERN: je ziet de scherpe, en de scan blijft zoals hij was', () async {
      final d = dienst();
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      expect(await d.blad(v, '', 2), scherp);
      expect(origineel(v, 2).readAsBytesSync(), klein);
      expect(d.stand(v).value.boekje!.helder, {0, 1, 2, 3, 4, 5});
      expect(d.stand(v).value.boekje!.versie, 7, reason: 'het is hetzelfde boekje');
    });

    test('een bladzijde die groot genoeg is, blijft van de motor af', () async {
      maker.bladen = [groot, klein, null, groot];
      final d = dienst();
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      expect(groepen, [['${kort(v)}/01.jpg']]);
      expect(d.stand(v).value.boekje!.helder, {1});
      expect(await d.blad(v, '', 0), groot);
    });

    test('uit in de instellingen: niets doen, en weer de scan tonen', () async {
      final d = dienst();
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      aan = false;
      expect(await d.blad(v, '', 2), klein);
      expect(d.helder(d.stand(v).value.boekje!, 2), isFalse);
      await d.zorg(w, '', openen: true);
      await d.scherpt(w);
      expect(d.stand(w).value.boekje!.helder, isEmpty);
      aan = true;
      expect(await d.blad(v, '', 2), scherp, reason: 'wat er al was, hoeft niet opnieuw');
    });

    test('ze komen er een paar tegelijk bij, en na een herstart is het werk niet weg', () async {
      final d = dienst();
      final gezien = <int>[];
      d.stand(v).addListener(() => gezien.add(d.stand(v).value.boekje?.helder.length ?? 0));
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      expect(gezien.toSet(), {0, 2, 4, 6});
      final n = groepen.length, vers = dienst();
      await vers.zorg(v, '', openen: true);
      await vers.scherpt(v);
      expect(groepen.length, n);
      expect(await vers.blad(v, '', 5), scherp);
    });

    test('een bladzijde die niet lukt, blijft de scan en komt niet terug', () async {
      lukt['03.jpg'] = false;
      final d = dienst();
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      expect(await d.blad(v, '', 3), klein);
      final n = groepen.length, vers = dienst();
      await vers.zorg(v, '', openen: true);
      await vers.scherpt(v);
      expect(groepen.length, n);
    });

    test('wat je opent gaat voor op wat er stil loopt', () async {
      wacht = Completer<void>();
      final d = dienst();
      await d.zorg(v, '', stil: true);
      await tot(() => groepen.isNotEmpty);
      await d.zorg(w, '', openen: true);
      wacht!.complete();
      await d.scherpt(w);
      await d.scherpt(v);
      expect([for (final g in groepen) g.first.split('/').first], [kort(v), kort(w), kort(w), kort(w), kort(v)]);
      expect([for (final g in groepen) g.length], [4, 2, 2, 2, 2]);
    });

    test('draait de motor hier niet, dan vraagt hij het pas na een herstart weer', () async {
      motor = false;
      final d = dienst();
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      await d.zorg(w, '', openen: true);
      await d.scherpt(w);
      expect(groepen.length, 1);
      expect(await d.blad(v, '', 1), klein);
      motor = true;
      final vers = dienst();
      await vers.zorg(v, '', openen: true);
      await vers.scherpt(v);
      expect(await vers.blad(v, '', 1), scherp);
    });

    test('op mobiele data komt de kleine kopie van de scherpe', () async {
      final d = dienst(v: (l) async {
        for (final b in l) {
          await b.naar.writeAsBytes(groot);
        }
        return List.filled(l.length, true);
      });
      await maker.maak(v, Directory('${map.path}/${v.sleutel}'));
      final eerst = await d.blad(v, '', 1, klein: true);
      await d.zorg(v, '', openen: true);
      await d.scherpt(v);
      final later = await d.blad(v, '', 1, klein: true);
      expect(img.decodeJpg(eerst!)!.height, 300);
      expect(img.decodeImage(later!)!.height, kKleinBlad);
    });
  });

  group('de ronde', () {
    BoekjeVeeg veeg(BoekjeDienst d) => BoekjeVeeg(dienst: d, vragen: () => [v, w], mag: () => true, adem: Duration.zero);

    test('wat er al lag wordt ook scherper, één boekje tegelijk', () async {
      for (final x in [v, w]) {
        await maker.maak(x, Directory('${map.path}/${x.sleutel}'));
      }
      final d = dienst();
      await veeg(d).ronde();
      expect(d.stand(v).value.boekje!.helder.length, 6);
      expect(d.stand(w).value.boekje!.helder.length, 6);
      expect([for (final g in groepen) g.first.split('/').first], [kort(v), kort(v), kort(w), kort(w)]);
      final n = groepen.length;
      await veeg(dienst()).ronde();
      expect(groepen.length, n, reason: 'klaar is klaar');
    });

    var gekeken = 0;
    Future<BoekjeDienst> metCd({Set<int> cd = const {2}, String bron = 'discogs:1'}) async {
      gekeken = 0;
      maker.uit = bron;
      for (final x in [v, w]) {
        final b = await maker.maak(x, Directory('${map.path}/${x.sleutel}'));
        await b.met(regel: 0).schrijf(Directory('${map.path}/${x.sleutel}'));
      }
      return BoekjeDienst(
          map: () => map,
          maker: maker,
          hoogteVan: (_) async => 600,
          kijkNa: (l) async {
            gekeken++;
            return [
              for (final b in l)
                if (b.blad.path.contains(v.sleutel) && cd.contains(int.parse(b.blad.uri.pathSegments.last.substring(0, 2)))) b,
            ].length;
          });
    }

    test('een oud boekje met een cd tussen de bladzijden wordt opnieuw samengesteld', () async {
      final d = await metCd();
      final nieuw = beeld(1000, tint: 200);
      maker.daarna = [groot, nieuw, groot, groot, groot, null];
      await veeg(d).ronde();
      expect(maker.opnieuwGemaakt, ['Een']);
      final b = d.stand(v).value.boekje!;
      expect((b.er.length, b.versie), (5, 8), reason: 'een ander getal, zodat een toestel zijn oude bladzijden weggooit');
      expect(await d.blad(v, '', 1), nieuw);
      expect(d.stand(w).value.boekje!.versie, 7);
      expect(map.listSync().length, 2, reason: 'geen mappen over');
      expect(gekeken, 2);
      await veeg(d).ronde();
      await veeg(dienst()).ronde();
      expect(gekeken, 2, reason: 'nagekeken is nagekeken');
      expect(maker.opnieuwGemaakt, ['Een']);
    });

    test('komt er minder uit dan er lag, dan blijft het oude boekje', () async {
      final d = await metCd();
      maker.daarna = [groot, groot];
      await veeg(d).ronde();
      expect(d.stand(v).value.boekje!.versie, 7);
      expect(await d.blad(v, '', 5), klein);
      maker.daarna = null;
      await veeg(await metCd()).ronde();
      expect((await Boekje.lees(Directory('${map.path}/${v.sleutel}')))!.bladen.length, 6);
      expect(map.listSync().length, 2);
    });

    // Van "Feels So Good" (Atomic Kitten) was een spread weg die nergens meer aan te zien was. Bij Discogs is elke scan los.
    test('uit het archief: altijd opnieuw, want wat er te veel weggelaten is zie je niet meer', () async {
      final d = await metCd(cd: const {}, bron: 'mb:x');
      maker.daarna = List.filled(8, groot);
      await veeg(d).ronde();
      expect(maker.opnieuwGemaakt, ['Een', 'Twee']);
      expect(d.stand(v).value.boekje!.er.length, 8);
    });

    test('van Discogs zonder iets raars: niet opnieuw', () async {
      await veeg(await metCd(cd: const {})).ronde();
      expect(gekeken, 2);
      expect(maker.opnieuwGemaakt, isEmpty);
    });

    test('komt er dan hetzelfde uit, dan blijft wat er lag', () async {
      final d = await metCd(cd: const {}, bron: 'mb:x');
      maker.daarna = List.filled(6, groot);
      await veeg(d).ronde();
      expect(d.stand(v).value.boekje!.versie, 7);
      await veeg(d).ronde();
      expect(maker.opnieuwGemaakt, ['Een', 'Twee'], reason: 'nagekeken is nagekeken');
    });

    Future<BoekjeDienst> vorige({String bron = 'mb:x', Set<int> cd = const {}}) async {
      final d = await metCd(cd: cd, bron: bron);
      for (final x in [v, w]) {
        final m = Directory('${map.path}/${x.sleutel}');
        await (await Boekje.lees(m))!.met(regel: kSamenRegel).schrijf(m);
      }
      return d;
    }

    test('van de vorige regel en niets dubbel: alleen kijken of er een digitaal boekje is', () async {
      final d = await vorige();
      await veeg(d).ronde();
      expect(maker.digitaalGevraagd, ['Een', 'Twee']);
      expect(gekeken, 2);
      expect(maker.opnieuwGemaakt, isEmpty, reason: 'ook uit het archief niet: dat is al eens opnieuw gedaan');
      await veeg(d).ronde();
      expect(maker.digitaalGevraagd, ['Een', 'Twee'], reason: 'nagekeken is nagekeken');
    });

    // "The Truth About Love" van P!nk was op 01-01 al nagekeken, en de dubbele bladzijde stond er nog in.
    test('van de vorige regel met iets dubbels erin: opnieuw samenstellen', () async {
      final d = await vorige(cd: const {2});
      maker.daarna = List.filled(5, groot);
      await veeg(d).ronde();
      expect(maker.opnieuwGemaakt, ['Een']);
      expect(d.stand(v).value.boekje!.er.length, 5);
      expect(d.stand(w).value.boekje!.versie, 7);
    });

    test('is dat er, dan komt het in de plaats, ook met minder bladzijden', () async {
      final d = await vorige(bron: 'discogs:1');
      maker
        ..digitale.add('Een')
        ..daarna = [groot, groot, groot, groot];
      await veeg(d).ronde();
      expect(maker.opnieuwGemaakt, ['Een']);
      final b = d.stand(v).value.boekje!;
      expect((b.bron, b.er.length), ('pdf:x', 4));
      expect(await d.blad(v, '', 1), groot);
      expect(d.stand(w).value.boekje!.er.length, 6);
    });

    test('had een album geen boekje, dan kijkt hij enkel of er een digitaal is', () async {
      for (final x in [v, w]) {
        await Boekje.geen(DateTime.now()).met(regel: kSamenRegel).schrijf(Directory('${map.path}/${x.sleutel}'));
      }
      maker
        ..digitale.add('Twee')
        ..daarna = List.filled(8, groot);
      final d = dienst();
      await veeg(d).ronde();
      expect(maker.gemaakt, isEmpty, reason: 'niet helemaal opnieuw zoeken');
      expect(maker.digitaalGevraagd, ['Een', 'Twee']);
      expect((d.stand(v).value.bestaat, d.stand(w).value.bestaat), (false, true));
      await veeg(d).ronde();
      expect(maker.digitaalGevraagd, ['Een', 'Twee']);
    });

    test('zwijgt het archief daarover, dan volgende keer weer', () async {
      final d = await vorige();
      maker.digitaalStoort = true;
      expect((await veeg(d).ronde()).over, 2);
      expect(await d.blad(v, '', 5), klein);
      maker.digitaalStoort = false;
      await veeg(d).ronde();
      expect(maker.digitaalGevraagd, ['Een', 'Twee', 'Een', 'Twee']);
    });

    test('kwam de cd terug omdat het archief zweeg, dan ook', () async {
      final d = await metCd();
      maker
        ..lager = true
        ..daarna = List.filled(6, groot);
      await veeg(d).ronde();
      await veeg(d).ronde();
      expect(maker.digitaalGevraagd.where((x) => x == 'Een').length, 2);
    });

    test('zwijgt het archief net dan, dan blijft het oude, en volgende keer weer', () async {
      final d = await metCd();
      maker.stoort = true;
      final r = await veeg(d).ronde();
      expect(r.over, 1);
      expect(await d.blad(v, '', 5), klein);
      maker
        ..stoort = false
        ..daarna = [groot, groot, groot, groot, groot, null];
      await veeg(d).ronde();
      expect(d.stand(v).value.boekje!.versie, 8);
    });
  });
}
