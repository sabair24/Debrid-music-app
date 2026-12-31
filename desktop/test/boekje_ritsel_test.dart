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
      expect(s.length / 44100, inInclusiveRange(.30, .60));
      expect(s.map((x) => x.abs()).reduce((x, y) => x > y ? x : y), inInclusiveRange(500, 2000));
      expect(s.first.abs() + s.last.abs(), lessThan(20));
    }
    expect(maakRitsel(1), maakRitsel(1), reason: 'elke keer hetzelfde bestand');
    expect(maakRitsel(0), isNot(maakRitsel(1)));
  });

  // Saber, 31-12-2026: "zoals een krant en te hard", toen "geen plof" en "te zwaar, het is een licht boekje van een cd".
  test('een licht blaadje: geen tikken, geen laag, geen plof, en zacht', () {
    for (var nr = 0; nr < kRitsels; nr++) {
      final b = maakRitsel(nr), d = ByteData.sublistView(b), tempo = d.getUint32(24, Endian.little);
      final s = [for (var i = 44; i < b.length; i += 2) d.getInt16(i, Endian.little) / 32768];
      double sterk(List<double> x) => math.sqrt(x.fold(0.0, (p, v) => p + v * v) / x.length);
      final alles = sterk(s), db = 20 * math.log(alles) / math.ln10;
      // Tot en met 3.9.857 was dit -29 tot -32.
      expect(db, inInclusiveRange(-47, -43), reason: 'geluid $nr');

      // Een tik steekt uit boven wat er vlak omheen klinkt: het oude geluid 5,7 tot 10 keer, dit rond 4.
      final rond = tempo * 30 ~/ 1000, vlak = tempo * 2 ~/ 1000, piek = s.map((v) => v.abs()).reduce(math.max);
      var tik = 0.0;
      for (var i = rond; i < s.length - rond; i += vlak ~/ 4) {
        final p = s.getRange(i - vlak, i + vlak).map((v) => v.abs()).reduce(math.max);
        if (p > piek / 4) tik = math.max(tik, p / sterk(s.sublist(i - rond, i + rond)));
      }
      expect(tik, lessThan(5), reason: 'geen losse tikken in $nr');

      // Wat er onder 500 Hz zit maakt het zwaar.
      var laag = 0.0, lager = 0.0;
      final a = 1 - math.exp(-2 * math.pi * 500 / tempo);
      final onder = [for (final x in s) lager += a * ((laag += a * (x - laag)) - lager)];
      expect(sterk(onder) / alles, lessThan(.12), reason: 'geen laag in $nr');

      // Eén keer op en weer weg: na de top komt er niets meer bij.
      final stuk = [for (var i = 0; i + rond <= s.length; i += rond) sterk(s.sublist(i, i + rond))];
      final top = stuk.indexOf(stuk.reduce(math.max));
      for (var i = top + 2; i < stuk.length; i++) {
        expect(stuk[i], lessThan(stuk[i - 1] * 1.2 + stuk[top] * .02), reason: 'geen plof in $nr');
      }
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
