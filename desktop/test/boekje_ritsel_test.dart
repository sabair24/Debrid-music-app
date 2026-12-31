import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/boekje/ritsel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('een geldige wav, zacht, en zonder tik aan het begin of het einde', () {
    for (var nr = 0; nr < kRitsels; nr++) {
      final b = maakRitsel(nr), d = ByteData.sublistView(b);
      expect(String.fromCharCodes(b.take(4)), 'RIFF');
      expect(d.getUint32(4, Endian.little), b.length - 8);
      expect(d.getUint32(40, Endian.little), b.length - 44);
      final s = [for (var i = 44; i < b.length; i += 2) d.getInt16(i, Endian.little)];
      expect(s.length / 22050, inInclusiveRange(.40, .80));
      expect(s.map((x) => x.abs()).reduce((x, y) => x > y ? x : y), inInclusiveRange(1200, 4200));
      expect(s.first.abs() + s.last.abs(), lessThan(20));
    }
    expect(maakRitsel(1), maakRitsel(1), reason: 'elke keer hetzelfde bestand');
    expect(maakRitsel(0), isNot(maakRitsel(1)));
  });

  // Saber, 31-12-2026: "klinkt nu meer zoals een krant en is te hard, subtiel maar hoorbaar". Een krant knispert: losse tikken
  // die ver boven de rest uitsteken, met veel hoog. Glad papier zucht.
  test('glad papier: geen knisperende pieken, weinig hoog, en zacht', () {
    for (var nr = 0; nr < kRitsels; nr++) {
      final b = maakRitsel(nr), d = ByteData.sublistView(b);
      final s = [for (var i = 44; i < b.length; i += 2) d.getInt16(i, Endian.little) / 32768];
      double sterk(Iterable<double> x) => math.sqrt(x.fold(0.0, (p, v) => p + v * v) / x.length);
      final alles = sterk(s), db = 20 * math.log(alles) / math.ln10;
      // Tot en met 3.9.857 was dit -29 tot -32.
      expect(db, inInclusiveRange(-44, -37), reason: 'geluid $nr');
      // Een tik steekt uit boven wat er vlak omheen klinkt: het oude geluid 5,7 tot 10 keer, dit onder 4.
      final piek = s.map((v) => v.abs()).reduce(math.max);
      var tik = 0.0;
      for (var i = 660; i < s.length - 660; i += 11) {
        final p = s.getRange(i - 40, i + 40).map((v) => v.abs()).reduce(math.max);
        if (p > piek / 4) tik = math.max(tik, p / sterk(s.sublist(i - 660, i + 660)));
      }
      expect(tik, lessThan(4.8), reason: 'geen losse tikken in $nr');
      // Het verschil tussen buren is het hoog.
      expect(sterk([for (var i = 1; i < s.length; i++) s[i] - s[i - 1]]) / alles, lessThan(.8), reason: 'niet schel: $nr');
    }
  });

  group('spelen', () {
    late Directory map;
    final gespeeld = <String>[];
    var getrild = 0;
    setUp(() {
      map = Directory.systemTemp.createTempSync('ritsel');
      gespeeld.clear();
      getrild = 0;
    });
    tearDown(() => map.deleteSync(recursive: true));
    Ritsel ritsel({bool aan = true, bool tv = false}) =>
        Ritsel(map: () => map, aan: () => aan, tv: tv, speler: gespeeld.add, tril: () async => getrild++);

    test('één blad klinkt telkens iets anders, een stapeltje heeft zijn eigen geluid', () async {
      final oud = File('${map.path}/geluid/papier1-0.wav')..createSync(recursive: true);
      final r = ritsel();
      await r.klaar();
      for (var i = 0; i < 4; i++) {
        r.blad(1);
      }
      r.blad(.5);
      expect(gespeeld.take(3).toSet().length, 3);
      expect(gespeeld[3], gespeeld[0]);
      expect(gespeeld.take(4), isNot(contains(gespeeld.last)));
      expect(File(gespeeld.last).existsSync(), isTrue);
      expect(getrild, 5);
      expect(oud.existsSync(), isFalse, reason: 'het vorige geluid ruimt hij op');
    });

    test('uitgezet: geen geluid, geen trilling, geen bestanden', () async {
      final r = ritsel(aan: false);
      await r.klaar();
      r.blad(1);
      expect((gespeeld.length, getrild, map.listSync().length), (0, 0, 0));
    });

    test('op een tv nooit door de muziek heen', () async {
      final r = ritsel(tv: true);
      await r.klaar();
      r.blad(1);
      expect((gespeeld.length, getrild), (0, 0));
    });
  });
}
