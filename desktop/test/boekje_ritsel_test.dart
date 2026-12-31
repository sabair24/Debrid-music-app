import 'dart:io';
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
      expect(s.length / 22050, inInclusiveRange(.25, .55));
      expect(s.map((x) => x.abs()).reduce((x, y) => x > y ? x : y), inInclusiveRange(7000, 8300));
      expect(s.first.abs() + s.last.abs(), lessThan(20));
    }
    expect(maakRitsel(1), maakRitsel(1), reason: 'elke keer hetzelfde bestand');
    expect(maakRitsel(0), isNot(maakRitsel(1)));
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
