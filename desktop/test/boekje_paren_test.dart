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

  // Bij 25 van de 352 boekjes uit het archief heet de opengevouwen omslag ook "voorkant". De eerste voorkant was al gekozen, en zo
  // bleef de achterkant leeg (01-01-2027).
  group('een omslag die "voorkant" heet', () {
    Scan omslag(int nr, {List<int>? rechts, List<int>? links}) => Scan(
        nr: nr, soort: ScanSoort.voor, w: 200, h: 100, heel: patroon(77), links: links ?? patroon(42), rechts: rechts ?? _voor);

    test('geeft de achterkant', () {
      final s = stelSamen([voor(0, 100, 100), omslag(1), boek(2, 200, 100), boek(3, 200, 100)]);
      expect(regel(s), '1:0 2:2L 3:2R 4:3L 5:3R 6:1L');
      expect(s.weg, isEmpty);
    });

    test('ook als hij slordig gescand is: .44 was de laagste', () {
      final half = [for (final (i, v) in _voor.indexed) (v * .5 + patroon(3100)[i] * .7).round()];
      expect(lijkt(half, _voor), inInclusiveRange(.42, .65));
      expect(regel(stelSamen([voor(0, 100, 100), omslag(1, rechts: half), boek(2, 200, 100)])), '1:0 2:2L 3:2R 4:1L');
    });

    test('een dubbele voorkant die iets anders toont, of links de voorkant heeft: niet', () {
      final vaag = [for (final (i, v) in _voor.indexed) (v * .3 + patroon(3200)[i] * .9).round()];
      expect(lijkt(vaag, _voor), inInclusiveRange(.2, .39));
      for (final o in [omslag(1, rechts: vaag), omslag(1, links: _voor)]) {
        final s = stelSamen([voor(0, 100, 100), o, boek(2, 200, 100)]);
        expect(regel(s), '1:0 2:2L 3:2R 4:leeg');
        expect(s.weg, {1: 'voor'});
      }
    });

    // "Middle Of Nowhere" van Hanson: met de strook van de scanner erbij lijkt hij nergens op.
    test('de rand van de scanner telt niet mee', () {
      final s = stelSamen([
        voor(0, 100, 100),
        Scan(
            nr: 1,
            soort: ScanSoort.voor,
            w: 200,
            h: 100,
            links: patroon(3300),
            rechts: patroon(3301),
            net: [patroon(42), _voor]),
        boek(2, 200, 100),
      ]);
      expect(regel(s), '1:0 2:2L 3:2R 4:1L');
    });

    test('zit er een gewone omslag bij, dan die', () {
      final s = stelSamen([voor(0, 100, 100), omslag(1), boek(2, 200, 100, rechts: _voor), boek(3, 200, 100)]);
      expect(s.bladzijden.last, (scan: 2, helft: Helft.links));
      expect(s.weg, {1: 'voor'});
    });
  });

  // "Greatest" van Duran Duran: op elke bladzijde staat hetzelfde grote woord.
  test('een spread die op de omslag lijkt maar niet in de details, blijft', () {
    List<int> fijn(int zaad) {
      final t = patroon(zaad);
      return [
        for (var y = 0; y < kFijn; y++)
          for (var x = 0; x < kFijn; x++) y > 30 && y < 66 ? 20 + t[(y * 24 + x) % 576] : 235,
      ];
    }

    final band = [for (var y = 0; y < 24; y++) for (var x = 0; x < 24; x++) y > 7 && y < 16 ? 65 : 235];
    Scan s(int nr, int zaad, {ScanSoort soort = ScanSoort.boekje}) => Scan(
        nr: nr, soort: soort, w: 200, h: 100, links: band, rechts: band, fijn: [fijn(zaad), fijn(zaad + 50)]);
    final uit = stelSamen([s(0, 4000, soort: ScanSoort.voor), s(1, 4001), s(2, 4002), s(3, 4000)]);
    expect(uit.weg, {3: 'zelfde omslag'});
  });

  // "Faithless 2.0": de voorkant van het doosje, en dan het boekje zelf, dat met dezelfde voorkant begint.
  group('begint het boekje met de voorkant', () {
    test('dan is die bladzijde de voorkant, en staat hij er één keer', () {
      final s = stelSamen([voor(0, 100, 100), for (var i = 1; i <= 4; i++) boek(i, 100, 100)], eersteIsVoorkant: true);
      expect(regel(s), '1:1 2:2 3:3 4:4');
      expect(s.weg, {0: 'voorkant staat in het boekje'});
      expect(s.gaten, 0);
    });

    test('het telt alleen voor een losse bladzijde die vooraan staat', () {
      expect(eersteLosse([voor(0, 100, 100), boek(1, 100, 100), boek(2, 100, 100)])!.nr, 1);
      expect(eersteLosse([voor(0, 100, 100), boek(1, 200, 100), boek(2, 100, 100)]), isNull);
      expect(eersteLosse([voor(0, 100, 100), rest(1, ScanSoort.cd, 100, 100), boek(2, 100, 100)])!.nr, 2);
    });

    test('hangt de achterkant aan de voorkant, dan blijft die, en gaat de losse weg', () {
      final s = stelSamen([voor(0, 200, 100), for (var i = 1; i <= 3; i++) boek(i, 100, 100)], eersteIsVoorkant: true);
      expect(regel(s), '1:0R 2:2 3:3 4:0L');
      expect(s.weg, {1: 'zelfde voorkant'});
    });

    test('zonder scan van de voorkant komt hij in de plaats van de hoes', () {
      final s = stelSamen([for (var i = 1; i <= 4; i++) boek(i, 100, 100)], hoes: patroon(1), eersteIsVoorkant: true);
      expect(regel(s), '1:1 2:2 3:3 4:4');
    });
  });

  // Gemeten op 31-12-2026 bij 13 echte boekjes: Dangerous stond er twee keer in, een keer gescand en een keer met de hand
  // gefotografeerd. Per spread leek dat .4 tot .7, evenveel als gewone tekstbladzijden onderling (.74). De reeks verraadt het.
  group('een digitaal boekje', () {
    String plek(List<double> maten, {bool omslag = false, bool hoes = true}) => digitaalSamen(maten, omslag: omslag, hoes: hoes)
        .map((p) => p == null ? '-' : p.scan == kHoesScan ? 'hoes' : '${p.scan}${{Helft.links: 'l', Helft.rechts: 'r'}[p.helft] ?? ''}')
        .join(' ');

    // "Take Care" heeft er acht, "Feels Like Home" zeven: allemaal even breed.
    test('brede bladzijden staan op volgorde, en het worden er altijd een even aantal', () {
      expect(plek(List.filled(8, 1056 / 793)), '0 1 2 3 4 5 6 7');
      expect(plek(List.filled(7, 1056 / 793)), '0 1 2 3 4 5 6 -');
      expect(plek(List.filled(4, 16 / 9)), '0 1 2 3', reason: 'een breed scherm is geen twee bladzijden');
    });

    test('twee bladzijden naast elkaar gaan doormidden en liggen naast elkaar', () {
      expect(plek([1, 2, 2, 1]), '0 1l 1r 2l 2r 3');
      expect(plek([1, 1, 2, 2, 1]), '0 1 - 2l 2r 3l 3r 4');
      expect(plek([.707, 1.414, 1.414, .707]), '0 1l 1r 2l 2r 3', reason: 'ook staande bladzijden');
      expect(plek([1.33, 2.66, 1.33]), '0 1l 1r 2');
    });

    test('begint het met de opengevouwen omslag, dan is links de achterkant', () {
      expect(plek([2, 2, 2], omslag: true), '0r 1l 1r 2l 2r 0l');
      expect(plek([2, 2, 1], omslag: true), '0r 1l 1r 2 - 0l');
    });

    test('begint het midden in het boekje, dan komt je eigen hoes ervoor', () {
      expect(plek([2, 2, 1]), 'hoes 0l 0r 1l 1r 2');
      expect(plek([2, 2, 1], hoes: false), '- 0l 0r 1l 1r 2');
    });

    test('een plaat van meer dan twee bladzijden breed blijft heel, en zonder maat valt hij weg', () {
      expect(plek([]), '');
      expect(plek([1, 3, 1, 1]), '0 1 2 3');
      expect(plek([1, 0, 1, 1, 1]), '0 2 3 4');
    });
  });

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

    List<Scan> los(int van, List<List<int>> bladen) => [
          for (final (i, b) in bladen.indexed) Scan(nr: van + i, soort: ScanSoort.boekje, w: 100, h: 100, heel: b),
        ];

    // "Toto IV": zeven losse bladzijden, en daarna dezelfde zeven nog eens.
    test('ook als het losse bladzijden zijn', () {
      final een = [for (var i = 0; i < 7; i++) patroon(2500 + i)];
      final s = stelSamen([voor(0, 100, 100), ...los(1, een), ...los(8, [for (final b in een) [for (final v in b) (v * .8 + 9).round()]])]);
      expect(s.echt, 8);
      expect(s.weg, {for (var i = 8; i <= 14; i++) i: 'tweede reeks'});
    });

    // "Western Dream": elke bladzijde is dezelfde lucht boven hetzelfde gras.
    test('losse bladzijden op hetzelfde papier blijven allemaal staan', () {
      final papier = patroon(2600);
      final s = stelSamen([
        voor(0, 100, 100),
        ...los(1, [
          for (var i = 0; i < 16; i++)
            [for (final (k, v) in patroon(2700 + i).indexed) (papier[k] * .8 + v * .2).round()],
        ]),
      ]);
      expect(s.echt, 17);
    });

    // "As I Am" van Alicia Keys: zes spreads, en die nog twee keer. De derde keer hoeft niet in volgorde te liggen.
    test('een derde keer erachteraan: ook weg, maar komt er iets nieuws bij, dan blijft alles erna', () {
      final een = reeks(1, 5), twee = reeks(6, 5, kopieVan: 1), derde = reeks(11, 5, kopieVan: 1);
      final door = [for (final i in const [3, 0, 4, 1, 2]) derde[i]];
      final s = stelSamen([voor(0, 100, 100), ...een, ...twee, ...door]);
      expect(s.weg.keys.toSet(), {for (var i = 6; i <= 15; i++) i});
      expect(s.echt, 11);
      final meer = stelSamen([voor(0, 100, 100), ...een, ...twee, ...door, ...reeks(20, 1)]);
      expect(meer.weg.keys.toSet(), {for (var i = 6; i <= 10; i++) i});
    });

    // "Stripped" van Christina Aguilera: de omslag, negen spreads, een slordige scan van de omslag, en die negen nog eens.
    test('de omslag die met de tweede reeks nog eens meekomt, gaat ook weg', () {
      final achter = patroon(42);
      Scan omslag(int nr, {bool slordig = false}) => Scan(
          nr: nr,
          soort: ScanSoort.boekje,
          w: 200,
          h: 100,
          links: slordig ? foto(achter, 3001) : achter,
          rechts: slordig ? foto(_voor, 3002) : _voor);
      final slordig = omslag(7, slordig: true);
      expect(lijkt(slordig.rechts, _voor), inInclusiveRange(.5, .8));
      final s = stelSamen([voor(0, 100, 100), omslag(1), ...reeks(2, 5), slordig, ...reeks(8, 5, kopieVan: 2)]);
      expect(s.weg, {7: 'zelfde omslag', for (var i = 8; i <= 12; i++) i: 'tweede reeks'});
      expect(s.echt, 12);
      // Ergens anders is zo'n slordige gelijkenis geen bewijs, een nette wel.
      expect(stelSamen([voor(0, 100, 100), omslag(1), slordig, ...reeks(20, 5)]).weg, isEmpty);
      expect(stelSamen([voor(0, 100, 100), omslag(1), ...reeks(20, 5), omslag(9)]).weg, {9: 'zelfde omslag'});
    });

    group('op details', () {
      /// Een bladzijde met regels tekst op strepen, zoals bij Atomic Kitten: [zaad] is de tekst.
      List<int> tekst(int zaad) {
        final t = patroon(zaad);
        return [
          for (var y = 0; y < kFijn; y++)
            for (var x = 0; x < kFijn; x++) (y ~/ 20).isEven ? 90 : 230 - (y % 4 < 2 ? t[(y * 24 + x) % 576] ~/ 3 : 0),
        ];
      }

      List<int> grof(List<int> f) => [
            for (var y = 0; y < 24; y++)
              for (var x = 0; x < 24; x++)
                [for (var b = 0; b < 4; b++) for (var a = 0; a < 4; a++) f[(y * 4 + b) * kFijn + x * 4 + a]].reduce((p, q) => p + q) ~/ 16,
          ];
      Scan s(int nr, int l, int r, {int licht = 0}) {
        final a = [for (final v in tekst(l)) v + licht], b = [for (final v in tekst(r)) v + licht];
        return Scan(nr: nr, soort: ScanSoort.boekje, w: 200, h: 100, links: grof(a), rechts: grof(b), fijn: [a, b]);
      }

      test('andere tekst op dezelfde strepen blijft, ook al lijkt hij verkleind', () {
        expect(lijkt(s(1, 1, 2).links, s(2, 3, 4).links), greaterThan(.97));
        expect(lijktFijn(tekst(1), tekst(3)), inInclusiveRange(.8, .9));
        expect(stelSamen([voor(0, 100, 100), s(1, 1, 2), s(2, 3, 4), s(3, 5, 6)]).weg, isEmpty);
      });

      test('één helft gelijk is niet genoeg', () {
        expect(stelSamen([voor(0, 100, 100), s(1, 1, 2), s(2, 1, 4), s(3, 5, 2)]).weg, isEmpty);
      });

      test('dezelfde scan, lichter: één keer', () {
        expect(stelSamen([voor(0, 100, 100), s(1, 1, 2), s(2, 3, 4), s(3, 1, 2, licht: 15)]).weg, {3: 'zelfde spread'});
      });

      test('een tweede scan ligt een paar punten verschoven', () {
        final a = tekst(7), b = [for (var y = 0; y < kFijn; y++) for (var x = 0; x < kFijn; x++) a[((y + 3) % kFijn) * kFijn + (x + 2) % kFijn]];
        expect(lijktFijn(a, b), greaterThan(.95));
      });

      test('details kijken niet naar licht of verloop', () {
        final a = tekst(7);
        expect(lijktFijn(a, [for (final (i, v) in a.indexed) v + i ~/ kFijn ~/ 2]), greaterThan(.9));
        expect(lijktFijn(a, const []), 0);
      });
    });

    // "The Truth About Love" van P!nk: de medewerkers stonden er twee keer in, want iemand had die spread opnieuw op de scanner
    // gelegd. Op de pc had zo'n een op de twintig boekjes een bladzijde te veel, vaak één keer los en één keer opengeslagen.
    group('dezelfde bladzijde opnieuw op de scanner gelegd', () {
      /// Regels tekst die bij [zaad] horen, onder een kop die op elke bladzijde van [kop] hetzelfde is. De tweede keer ligt het
      /// blad anders: [schaal] groter, en [naast] punten opgeschoven.
      List<int> druk(int zaad, {int kop = 0, double schaal = 1, double naast = 0}) {
        final t = patroon(zaad), k = patroon(8000 + kop);
        double punt(int i, int j) {
          if (i < 0 || j < 0) return 235;
          final uit = (kop > 0 && j < 14 ? k : t)[(j * 41 + i) % 576];
          return j.isOdd ? 235 : (uit < 90 ? 235 : 40 + uit / 4);
        }

        return [
          for (var y = 0; y < kFijn; y++)
            for (var x = 0; x < kFijn; x++)
              () {
                final u = (x / schaal + naast) / 2.5, v = (y / schaal + naast) / 2.5, i = u.floor(), j = v.floor(), a = u - i, b = v - j;
                return ((punt(i, j) * (1 - a) + punt(i + 1, j) * a) * (1 - b) + (punt(i, j + 1) * (1 - a) + punt(i + 1, j + 1) * a) * b)
                    .round();
              }(),
        ];
      }

      List<int> grof(List<int> f) => [
            for (var y = 0; y < 24; y++)
              for (var x = 0; x < 24; x++)
                [for (var b = 0; b < 4; b++) for (var a = 0; a < 4; a++) f[(y * 4 + b) * kFijn + x * 4 + a]].reduce((p, q) => p + q) ~/ 16,
          ];
      Scan spread(int nr, List<int> l, List<int> r) =>
          Scan(nr: nr, soort: ScanSoort.boekje, w: 200, h: 100, links: grof(l), rechts: grof(r), fijn: [l, r]);
      Scan los(int nr, List<int> f, {ScanSoort soort = ScanSoort.boekje}) =>
          Scan(nr: nr, soort: soort, w: 100, h: 100, heel: grof(f), fijn: [f]);
      List<int> weer(int zaad, {int kop = 0}) => druk(zaad, kop: kop, schaal: 1.04, naast: 1.5);
      final begin = [los(0, druk(1), soort: ScanSoort.voor), for (var i = 0; i < 3; i++) spread(i + 1, druk(10 + i), druk(20 + i))];

      test('een spread staat er één keer in', () {
        expect(lijktFijn(druk(10), weer(10)), lessThan(.9), reason: 'punt voor punt lijkt hij niet genoeg');
        expect(stelSamen([...begin, spread(4, weer(10), weer(20))]).weg, {4: 'zelfde spread'});
      });

      test('maar één helft is niet genoeg: dan is het een uitvouwblad dat per twee gescand is', () {
        expect(stelSamen([...begin, spread(4, weer(10), druk(40))]).weg, isEmpty);
      });

      test('dezelfde kop boven een andere tekst blijft', () {
        final a = spread(1, druk(10, kop: 1), druk(20, kop: 1)), b = spread(2, druk(11, kop: 1), druk(21, kop: 1));
        expect(stelSamen([begin.first, a, b]).weg, isEmpty);
      });

      test('eerst los en dan opengeslagen: de eerste keer telt', () {
        final s = stelSamen([begin.first, los(1, druk(10)), los(2, druk(20)), spread(3, druk(11), druk(21)), spread(4, weer(10), weer(20))]);
        expect(s.weg, {4: 'staat er al los'});
      });

      test('eerst opengeslagen en dan los, of maar één helft los: de losse gaat weg', () {
        expect(stelSamen([...begin, los(4, weer(20)), los(5, druk(50))]).weg, {4: 'staat ook op een spread'});
        expect(stelSamen([...begin, los(4, weer(10)), los(5, weer(20))]).weg, {4: 'staat ook op een spread', 5: 'staat ook op een spread'});
        expect(stelSamen([begin.first, los(1, druk(10)), los(2, druk(50)), spread(3, weer(10), druk(21))]).weg,
            {1: 'staat ook op een spread'});
      });

      test('de opengevouwen omslag, krapper gescand dan de voorkant: links is de achterkant', () {
        final omslag = spread(1, druk(30), druk(1, schaal: 1.03, naast: 2));
        expect(lijkt(omslag.rechts, begin.first.heel), lessThan(.8));
        final s = stelSamen([begin.first, omslag, begin[2], begin[3]]);
        expect(regel(s), '1:0 2:2L 3:2R 4:3L 5:3R 6:1L');
      });

      test('en staat de omslag er dan nog eens in, dan gaat die weg', () {
        final s = stelSamen([begin.first, spread(1, druk(30), druk(1)), begin[2], begin[3], spread(4, weer(30), weer(1))]);
        expect(s.weg, {4: 'zelfde omslag'});
      });
    });

    test('ontbreekt er maar één, dan blijft de laatste van de eerste reeks gewoon staan', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 8), ...reeks(9, 7, kopieVan: 1)]);
      expect(s.weg.keys, [for (var i = 9; i <= 15; i++) i]);
    });

    test('een paar spreads die op elkaar lijken is geen tweede reeks', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 8), ...reeks(9, 2, kopieVan: 1)]);
      expect(s.echt, 21);
    });

    test('een lang boekje waarvan het begin terugkomt: twijfel, dus alles blijft', () {
      final s = stelSamen([voor(0, 100, 100), ...reeks(1, 12), ...reeks(13, 5, kopieVan: 1)]);
      expect(s.echt, 35);
    });

    // "Parade": elke tekstbladzijde staat op hetzelfde verloop van geel naar rood. Verkleind lijken ze .95 tot .986 op elkaar,
    // en zo vielen er twee echte spreads uit het boekje.
    test('tekst op hetzelfde sterke verloop is geen dubbele spread', () {
      List<int> blad(int zaad) => [
            for (final (k, v) in patroon(zaad).indexed) (20 + (k ~/ 24) * 9 + (v - 120) * .15).round(),
          ];
      final s = stelSamen([
        voor(0, 100, 100),
        for (var i = 0; i < 8; i++)
          Scan(nr: i + 1, soort: ScanSoort.boekje, w: 200, h: 100, links: blad(2800 + i), rechts: blad(2900 + i)),
      ]);
      expect(lijkt(blad(2800), blad(2801)), inInclusiveRange(.97, .99));
      expect(s.weg, isEmpty);
      expect(s.echt, 17);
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
