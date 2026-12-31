import 'package:debridmusic/boekje/paren.dart';
import 'package:flutter_test/flutter_test.dart';

/// Een patroon van 24 bij 24 dat bij [zaad] hoort: twee zaden lijken niet op elkaar.
List<int> patroon(int zaad, {int ruis = 0}) {
  var x = zaad * 7919 + 17;
  return List.generate(576, (i) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    return (((x >> 16) % 200) + 20 + (ruis == 0 ? 0 : (i * 31 % ruis))).clamp(0, 255);
  });
}

final _voor = patroon(1);
Scan voor(int nr, int w, int h) => Scan(nr: nr, soort: ScanSoort.voor, w: w, h: h, heel: _voor, links: patroon(900), rechts: patroon(901));
Scan boek(int nr, int w, int h, {List<int>? heel, List<int>? rechts}) => Scan(
    nr: nr,
    soort: ScanSoort.boekje,
    w: w,
    h: h,
    heel: heel ?? patroon(100 + nr),
    links: patroon(300 + nr),
    rechts: rechts ?? patroon(500 + nr));
Scan rest(int nr, ScanSoort s, int w, int h) => Scan(nr: nr, soort: s, w: w, h: h, heel: patroon(700 + nr));

/// "1:0 2:2L 3:2R": welke scan op welke bladzijde.
String regel(Samenstelling s) => [
      for (final (i, b) in s.bladzijden.indexed)
        '${i + 1}:${b == null ? 'leeg' : '${b.scan}${switch (b.helft) { Helft.heel => '', Helft.links => 'L', Helft.rechts => 'R' }}'}'
    ].join(' ');

void main() {
  group('de vier persingen van Thriller', () {
    test('2001: acht dubbele scans, de eerste is de omslag', () {
      final s = stelSamen([
        voor(0, 2835, 2827),
        boek(1, 5690, 2831, rechts: patroon(1, ruis: 9)),
        for (var i = 2; i <= 8; i++) boek(i, 5670, 2809),
      ]);
      expect(regel(s), '1:0 2:2L 3:2R 4:3L 5:3R 6:4L 7:4R 8:5L 9:5R 10:6L 11:6R 12:7L 13:7R 14:8L 15:8R 16:1L');
      expect(s.gaten, 0);
    });

    test('1982: losse pagina\'s, en een dubbele die links hoort te beginnen', () {
      final s = stelSamen([
        voor(0, 1200, 1200),
        for (var i = 2; i <= 10; i++) boek(i, 600, 602),
        boek(11, 600, 298),
        for (var i = 12; i <= 20; i++) boek(i, 600, 607),
      ]);
      expect(regel(s),
          '1:0 2:2 3:3 4:4 5:5 6:6 7:7 8:8 9:9 10:10 11:leeg 12:11L 13:11R 14:12 15:13 16:14 17:15 18:16 19:17 20:18 21:19 22:20');
      expect(s.gaten, 1);
    });

    test('Europa 2001: cd, achterkant, doosje en tweede voorkant vallen weg', () {
      final s = stelSamen([
        voor(0, 250, 242),
        rest(1, ScanSoort.achter, 250, 191),
        rest(2, ScanSoort.anders, 250, 191),
        boek(3, 250, 121, rechts: patroon(1, ruis: 20)),
        for (var i = 4; i <= 10; i++) boek(i, 250, 121),
        rest(11, ScanSoort.anders, 124, 250),
        boek(13, 250, 250),
        rest(14, ScanSoort.cd, 250, 250),
        voor(15, 250, 224),
      ]);
      expect(regel(s),
          '1:0 2:4L 3:4R 4:5L 5:5R 6:6L 7:6R 8:7L 9:7R 10:8L 11:8R 12:9L 13:9R 14:10L 15:10R 16:13 17:leeg 18:3L');
    });

    test('Engeland 1982: twaalf dubbele scans worden 24 bladzijden', () {
      final s = stelSamen([
        voor(0, 250, 249),
        rest(1, ScanSoort.achter, 250, 194),
        boek(2, 250, 122, rechts: patroon(1, ruis: 12)),
        for (var i = 3; i <= 13; i++) boek(i, 250, 123),
        rest(14, ScanSoort.cd, 248, 250),
      ]);
      expect(s.bladzijden.length, 24);
      expect(regel(s), endsWith('22:13L 23:13R 24:2L'));
      expect(s.gaten, 0);
    });
  });

  test('de voorkant zelf is de opengevouwen omslag: links wordt de achterkant', () {
    final s = stelSamen([
      Scan(nr: 0, soort: ScanSoort.voor, w: 2000, h: 1000, heel: patroon(5), links: patroon(6), rechts: _voor),
      boek(1, 2000, 1000),
    ]);
    expect(regel(s), '1:0R 2:1L 3:1R 4:0L');
  });

  test('een losse scan die de voorkant nog eens toont, telt niet mee', () {
    final s = stelSamen([voor(0, 1000, 1000), boek(1, 1000, 1000, heel: patroon(1, ruis: 6)), boek(2, 2000, 1000)]);
    expect(regel(s), '1:0 2:2L 3:2R 4:leeg');
  });

  test('zonder voorkant bij de scans komt de hoes van het album vooraan', () {
    final s = stelSamen([boek(3, 2000, 1000), boek(4, 2000, 1000, rechts: patroon(1, ruis: 9))], hoes: _voor);
    expect(regel(s), '1:-1 2:3L 3:3R 4:4L');
  });

  test('een uitvouwblad van drie of meer bladzijden breed past niet en valt weg', () {
    final s = stelSamen([voor(0, 1000, 1000), boek(1, 3000, 1000), boek(2, 2000, 1000)]);
    expect(regel(s), '1:0 2:2L 3:2R 4:leeg');
    expect(s.weg.keys, [1]);
  });

  test('zonder scans is er niets', () {
    expect(stelSamen(const []).bladzijden, isEmpty);
    expect(stelSamen(const []).echt, 0);
    expect(stelSamen([voor(0, 1000, 1000)]).echt, 1);
  });

  test('gelijkenis kijkt niet naar licht en contrast', () {
    final a = patroon(3);
    expect(lijkt(a, [for (final v in a) (v * .5 + 40).round()]), greaterThan(.99));
    expect(lijkt(a, patroon(4)).abs(), lessThan(.2));
    expect(lijkt(List.filled(576, 9), a), 0);
    expect(lijkt(a, const []), 0);
  });

  // Gemeten op 31-12-2026 bij 13 echte boekjes: Dangerous stond er twee keer in, een keer gescand en een keer met de hand
  // gefotografeerd. Per spread leek dat .4 tot .7, evenveel als gewone tekstbladzijden onderling (.74). De reeks verraadt het.
  group('dezelfde scan twee keer', () {
    /// [a], voor een deel overtekend met iets anders: zo lijkt een slordige foto op de nette scan.
    List<int> foto(List<int> a, int zaad) {
      final b = patroon(zaad);
      return [for (var i = 0; i < a.length; i++) (a[i] + b[i]) ~/ 2];
    }

    List<Scan> reeks(int van, int n, {int? kopieVan}) => [
          for (var i = 0; i < n; i++)
            Scan(
                nr: van + i,
                soort: ScanSoort.boekje,
                w: 200,
                h: 100,
                links: kopieVan == null ? patroon(300 + van + i) : foto(patroon(300 + kopieVan + i), 1500 + i),
                rechts: kopieVan == null ? patroon(500 + van + i) : foto(patroon(500 + kopieVan + i), 1700 + i)),
        ];

    test('een heel boekje dat er nog eens achter staat, valt weg', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 8), ...reeks(9, 8, kopieVan: 1)]);
      expect(s.echt, 17);
      expect(s.weg.keys, [for (var i = 9; i <= 16; i++) i]);
      expect(s.weg[9], 'tweede reeks');
    });

    test('ook als de bladzijden van één reeks meer op elkaar lijken dan op hun dubbel', () {
      List<int> meng(List<int> a, List<int> b, double deel) =>
          [for (var i = 0; i < a.length; i++) (a[i] * deel + b[i] * (1 - deel)).round()];
      final papier = patroon(2000);
      final eerste = [
        for (var i = 0; i < 11; i++)
          Scan(
              nr: i + 1,
              soort: ScanSoort.boekje,
              w: 200,
              h: 100,
              links: meng(papier, patroon(2100 + i), .6),
              rechts: meng(papier, patroon(2200 + i), .6)),
      ];
      final tweede = [
        for (var i = 0; i < 11; i++)
          Scan(
              nr: i + 12,
              soort: ScanSoort.boekje,
              w: 200,
              h: 100,
              links: meng(patroon(2100 + i), patroon(2300 + i), .5),
              rechts: meng(patroon(2200 + i), patroon(2400 + i), .5)),
      ];
      expect(lijkt(eerste[0].links, eerste[1].links), greaterThan(lijkt(eerste[0].links, tweede[0].links)));
      final s = stelSamen([voor(0, 100, 100), ...eerste, ...tweede]);
      expect(s.weg.keys, [for (var i = 12; i <= 22; i++) i]);
    });

    test('ook als er in de tweede reeks een ontbreekt aan het einde', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 8), ...reeks(9, 6, kopieVan: 1)]);
      expect(s.echt, 17);
    });

    test('een paar spreads die op elkaar lijken is geen tweede reeks', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 8), ...reeks(9, 2, kopieVan: 1)]);
      expect(s.echt, 21);
    });

    test('een lang boekje waarvan het begin terugkomt: twijfel, dus alles blijft', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 12), ...reeks(13, 5, kopieVan: 1)]);
      expect(s.echt, 35);
    });

    test('precies dezelfde spread nog eens: één keer', () {
      final s = stelSamen([
        voor(0, 100, 100),
        ...reeks(1, 6),
        Scan(nr: 7, soort: ScanSoort.boekje, w: 200, h: 100, links: patroon(303), rechts: patroon(503)),
      ]);
      expect(s.weg, {7: 'zelfde spread'});
      expect(s.echt, 13);
    });

    test('de achterkant los en nog eens op de omslag: één keer', () {
      final s = stelSamen([
        voor(0, 100, 100),
        ...reeks(1, 3),
        boek(4, 100, 100, heel: patroon(42)),
        Scan(nr: 5, soort: ScanSoort.boekje, w: 200, h: 100, links: patroon(42, ruis: 7), rechts: patroon(1, ruis: 9)),
      ]);
      expect(regel(s), '1:0 2:1L 3:1R 4:2L 5:2R 6:3L 7:3R 8:5L');
      expect(s.weg, {4: 'zelfde achterkant'});
    });
  });
}
