// De draaitafelproef (Saber, 26-12-2026, bij Britney "In the Zone", vinyl 16/48: "wil je eens nagaan of al de liedjes
// echte vinyl kwaliteit zijn … wees streng"). Een plaat staat nooit perfect in het midden: het tempo golft één keer per
// omwenteling. Een digitale kopie loopt overal gelijk met je cd, of drijft kaarsrecht weg.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/draaitafel.dart';
import 'package:debridmusic/draaitafel_meter.dart';
import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/versie_acties.dart';
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vinylspoor.dart';
import 'package:flutter_test/flutter_test.dart';

const _hz = 44100;

/// Iets dat op muziek lijkt: ruis in slagen van wisselende lengte en klank, zonder herhaling. [zaad]: een ander nummer.
Float32List _muziek(int seconden, {int zaad = 1}) {
  final r = math.Random(zaad);
  final uit = Float32List(seconden * _hz);
  var i = 0;
  while (i < uit.length) {
    final duur = (_hz * (0.12 + 0.5 * r.nextDouble())).round();
    final sterk = 0.1 + 0.5 * r.nextDouble(), dof = 0.05 + 0.9 * r.nextDouble(), toon = 80 + 900 * r.nextDouble();
    var laag = 0.0;
    for (var j = 0; j < duur && i < uit.length; j++, i++) {
      laag += dof * ((r.nextDouble() * 2 - 1) - laag);
      final uitsterven = math.exp(-3.0 * j / duur);
      uit[i] = sterk * uitsterven * (0.7 * laag + 0.3 * math.sin(2 * math.pi * toon * j / _hz));
    }
  }
  return uit;
}

/// [bron] zoals een andere weg hem afspeelt: [vooraf] s stilte, [snelheid] sneller, een golf van [golfUs] µs op [golfHz],
/// [ruis] erbij. [wiebelUs]: een loopwerk dat onregelmatig wiebelt, op vier tempo's door elkaar.
Float32List _kopie(Float32List bron,
    {double vooraf = 0,
    double snelheid = 0,
    double golfUs = 0,
    double golfHz = 0,
    double ruis = 0,
    double wiebelUs = 0,
    double sterkte = 0.8}) {
  final r = math.Random(99);
  final uit = Float32List(bron.length + (vooraf * _hz).round());
  for (var i = 0; i < uit.length; i++) {
    final t = i / _hz - vooraf;
    var w = 0.0;
    if (wiebelUs > 0) {
      for (final (f, g) in const [(0.31, 0.023), (0.47, 0.031), (0.93, 0.041), (1.37, 0.017)]) {
        w += wiebelUs * 1e-6 * math.sin(2 * math.pi * (f * t + 6 * math.sin(2 * math.pi * g * t)));
      }
    }
    final x = (t * (1 + snelheid) + golfUs * 1e-6 * math.sin(2 * math.pi * golfHz * t) + w) * _hz;
    final k = x.floor();
    var v = 0.0;
    if (k >= 1 && k + 2 < bron.length) {
      final f = x - k, p0 = bron[k - 1], p1 = bron[k], p2 = bron[k + 1], p3 = bron[k + 2];
      v = p1 + 0.5 * f * (p2 - p0 + f * (2 * p0 - 5 * p1 + 4 * p2 - p3 + f * (3 * (p1 - p2) + p3 - p0)));
    }
    uit[i] = sterkte * v + ruis * (r.nextDouble() * 2 - 1);
  }
  return uit;
}

/// Een kleine FLAC: alleen de kop ([hz], [bits], [sec] en de MD5) en de tags.
/// Zonder [md5] zoals veel programma's hem schrijven: zestien nullen. [klank]: de bytes van het geluid.
Uint8List _flac(
    {required int hz,
    required int bits,
    int sec = 200,
    Map<String, String> tags = const {},
    required int? md5,
    List<int>? klank}) {
  final uit = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> b, bool laatste) => uit
    ..add([(laatste ? 0x80 : 0) | type, (b.length >> 16) & 0xFF, (b.length >> 8) & 0xFF, b.length & 0xFF])
    ..add(b);
  final n = hz * sec;
  final si = Uint8List(34)
    ..setRange(10, 18, [
      (hz >> 12) & 0xFF, (hz >> 4) & 0xFF, ((hz & 0xF) << 4) | 2 | (((bits - 1) >> 4) & 1), //
      (((bits - 1) & 0xF) << 4) | ((n >> 32) & 0xF), (n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF,
    ])
    ..setRange(18, 34, [for (var i = 0; i < 16; i++) md5 == null ? 0 : (md5 + i) & 0xFF]);
  blok(0, si, false);
  List<int> u32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];
  final regels = [for (final e in tags.entries) utf8.encode('${e.key}=${e.value}')];
  blok(4, [...u32(4), ...ascii.encode('test'), ...u32(regels.length), for (final r in regels) ...[...u32(r.length), ...r]],
      true);
  uit.add(klank ?? List.filled(8192, 0x5A));
  return uit.toBytes();
}

const _cdOordeel = Echtheidsoordeel(
    bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16, afkapHz: 21100);
const _hires = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen,
    boven: Bovenband.vol,
    band: Bandbreedte.doorlopend,
    gebruikteBits: 24,
    streng: true,
    ultraMed: -50,
    randDb: 3);

Draai _d(Draaisoort s, {int toeren = 0, double golf = 0.4, double maal = 2, double tril = 3, double ppm = 0}) =>
    (soort: s, toeren: toeren, golfUs: golf, maal: maal, trilUs: tril, ppm: ppm, seconden: 200);
final _plaat = _d(Draaisoort.plaat, toeren: 33, golf: 342, maal: 133, tril: 300, ppm: 900);
final _digitaal = _d(Draaisoort.digitaal);
final _geen = _d(Draaisoort.geenDraai, golf: 9, maal: 3, tril: 90);

void main() {
  final cd = _muziek(80);
  const t33 = 100 / 180, t45 = 0.75;

  group('meetDraai', () {
    test('DE KERN: een golf op 33 toeren is een plaat, ook 0,5 % te snel en met groefruis', () {
      final d = meetDraai(cd, _kopie(cd, vooraf: 1.7, snelheid: 0.005, golfUs: 120, golfHz: t33 * 1.005, ruis: 0.004))!;
      expect(d.soort, Draaisoort.plaat);
      expect(d.toeren, 33);
      expect(d.golfUs, closeTo(120, 25));
      expect(d.ppm.abs(), closeTo(5000, 60));
    });

    test('een draaitafel die 1 % te traag draait: ook dan gevonden', () {
      // Ook de omwenteling duurt dan 1 % langer: in de tijd van de cd ligt de golf dus nog altijd op 33⅓.
      final d = meetDraai(cd, _kopie(cd, vooraf: 1.1, snelheid: -0.01, golfUs: 150, golfHz: t33 * 0.99, ruis: 0.004))!;
      expect(d.soort, Draaisoort.plaat);
      expect(d.ppm.abs(), closeTo(10000, 150));
    });

    test('een plaat op 45 toeren', () {
      final d = meetDraai(cd, _kopie(cd, vooraf: 0.4, snelheid: -0.001, golfUs: 60, golfHz: t45, ruis: 0.002))!;
      expect(d.soort, Draaisoort.plaat);
      expect(d.toeren, 45);
    });

    test('DE KERN: je cd met ruis eroverheen is geen plaat — daar geloofde de app in (Shania Twain, 26-12-2026)', () {
      final d = meetDraai(cd, _kopie(cd, vooraf: 2.3, ruis: 0.004))!;
      expect(d.soort, Draaisoort.digitaal);
      expect(d.ppm.abs(), lessThan(5));
    });

    test('een digitale kopie die kaarsrecht wegdrijft, is ook geen plaat (Mamy Blue: 653 ppm)', () {
      final d = meetDraai(cd, _kopie(cd, vooraf: 0.9, snelheid: -0.000653, ruis: 0.001))!;
      expect(d.soort, Draaisoort.digitaal);
      expect(d.ppm.abs(), closeTo(653, 30));
    });

    test('een golf die niet bij een toerental hoort, bewijst geen plaat', () {
      final d = meetDraai(cd, _kopie(cd, golfUs: 120, golfHz: 0.65, ruis: 0.002))!;
      expect(d.soort, Draaisoort.geenDraai);
    });

    test('een golfje van 6 µs is geen plaat: een maat van 1,8 s wiegt in dezelfde pas (Ace of Base)', () {
      expect(meetDraai(cd, _kopie(cd, golfUs: 6, golfHz: t33, ruis: 0.0005))!.soort, Draaisoort.digitaal);
      expect(meetDraai(cd, _kopie(cd, golfUs: 20, golfHz: t33, ruis: 0.0005))!.soort, Draaisoort.plaat,
          reason: 'de kleinste echte plaat: 15 µs');
    });

    test('een golf naast het toerental telt niet', () {
      expect(meetDraai(cd, _kopie(cd, golfUs: 120, golfHz: t33 * 1.018, ruis: 0.002))!.soort, Draaisoort.geenDraai);
    });

    test('een golf over twee omwentelingen is ook een draaitafel (Toto, Rosanna)', () {
      final d = meetDraai(cd, _kopie(cd, vooraf: 0.6, snelheid: 0.004, golfUs: 105, golfHz: t33 / 2 * 1.004, ruis: 0.003))!;
      expect(d.soort, Draaisoort.plaat);
      expect(d.toeren, 33);
    });

    // De lijn zelf, zoals hij uit een echt nummer kwam: [golven] als (µs, Hz), tien punten per seconde.
    Draai? lijn(List<(double, double)> golven, {double sec = 250}) {
      final toeval = math.Random(7);
      return draaiOordeel([
        for (var i = 0; i < sec * 10; i++)
          (
            i / 10,
            (golven.fold<double>(0, (s, g) => s + g.$1 * math.sin(2 * math.pi * g.$2 * i / 10)) +
                    30 * (toeval.nextDouble() - .5)) *
                _hz /
                1e6
          )
      ]);
    }

    test('DE KERN: een sterkere golf vlak naast het toerental (de snaar) verbergt de plaat niet (Michael Jackson)', () {
      final d = lijn([(71, t33), (138, 0.5442)])!;
      expect((d.soort, d.toeren), (Draaisoort.plaat, 33));
      expect(d.golfUs, closeTo(71, 12), reason: 'de golf van de plaat, niet die van de snaar');
      expect(lijn([(138, 0.5442)])!.soort, isNot(Draaisoort.plaat), reason: 'de snaar alleen bewijst geen toerental');
    });

    test('een plaat die 1 % naast het toerental golft, telt nog (50 Cent, Candy Shop)', () {
      expect(lijn([(335, 0.5500)], sec: 207)!.soort, Draaisoort.plaat);
      expect(lijn([(335, 0.5450)], sec: 207)!.soort, isNot(Draaisoort.plaat));
    });

    test('een golf over twee omwentelingen op 45 toeren (Backstreet Boys, Spanish Eyes)', () {
      final d = lijn([(597, t45 / 2)])!;
      expect((d.soort, d.toeren), (Draaisoort.plaat, 45));
    });

    test('wiebelt de lijn zo hard dat een golf erin zou wegvallen: niet te meten, geen nee (Etta James, At Last)', () {
      expect(meetDraai(cd, _kopie(cd, wiebelUs: 700, ruis: 0.002)), isNull);
    });

    test('een ander nummer, of te weinig muziek: niet te meten, dus geen oordeel', () {
      expect(meetDraai(cd, _muziek(80, zaad: 7)), isNull);
      expect(meetDraai(Float32List(5 * _hz), Float32List(5 * _hz)), isNull);
      expect(meetDraai(Float32List(80 * _hz), cd), isNull, reason: 'stilte');
    });
  });

  group('het bewijs voor vinyl', () {
    Soortbewijs vinyl(Draai? d, {double? stilste = -58, Echtheidsoordeel? o = _cdOordeel}) =>
        soortBewijs(Kopiesoort.vinyl, o, kopHz: 48000, kopBits: 16, stilste: stilste, draai: d);

    test('DE KERN: "nergens stil" is geen bewijs meer als de proef zegt dat hij digitaal is', () {
      expect(vinyl(null).stand, Bewijsstand.bewezen, reason: 'niet gemeten: zoals het was');
      final b = vinyl(_digitaal);
      expect(b.stand, Bewijsstand.onbewezen);
      expect(b.waarom, 'geen plaat: hij loopt gelijk met je cd, zonder de golf van een draaitafel');
    });

    test('de golf van een draaitafel bewijst een plaat, ook als de ripper de stiltes dempte', () {
      expect(vinyl(_plaat).stand, Bewijsstand.bewezen);
      expect(vinyl(_plaat).waarom, 'van een plaat op 33 toeren: een golf van 342 µs');
      expect(vinyl(_plaat, stilste: -200).stand, Bewijsstand.bewezen);
      expect(vinyl(_plaat, stilste: null).stand, Bewijsstand.bewezen);
    });

    test('gemeten zonder golf: niet bewezen, dus geen vinyl', () {
      expect(vinyl(_geen).stand, Bewijsstand.onbewezen);
      expect(vinyl(_geen).waarom, 'geen golf van een draaitafel gevonden naast je cd');
    });

    test('DE KERN: de meting wint van "bestaat niet op vinyl" (Discogs) — Fever, Moves like Jagger, 26-12-2026', () {
      Soortbewijs nee(Draai? d) =>
          soortBewijs(Kopiesoort.vinyl, _cdOordeel, kopHz: 48000, kopBits: 16, stilste: -58, opVinyl: false, draai: d);
      expect(nee(_plaat).stand, Bewijsstand.bewezen);
      for (final d in [null, _digitaal, _geen]) {
        expect(nee(d).stand, Bewijsstand.onbewezen, reason: '$d');
      }
    });

    test('nep blijft nep: een plaat die uit een mp3 komt, bewijst niets', () {
      const mp3 = Echtheidsoordeel(
          bits: Bitdiepte.onbekend,
          boven: Bovenband.onbekend,
          band: Bandbreedte.afgekapt,
          gebruikteBits: 16,
          afkapHz: 16000,
          wandDb: 60);
      expect(vinyl(_plaat, o: mp3).stand, Bewijsstand.onbewezen);
      expect(vinyl(_plaat, o: null).stand, Bewijsstand.ongemeten);
    });
  });

  group('met bestanden', () {
    late Directory root;
    late String sep, anker;
    String schrijf(String pad, Uint8List bytes) {
      final f = File('${root.path}$sep$pad');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
      return f.path;
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('dm_draai_');
      sep = Platform.pathSeparator;
      versies.wis();
      resetSoortenVoorToets();
      resetEchtheidVoorTest();
      anker = schrijf('Up!${sep}02.flac', _flac(hz: 44100, bits: 16, md5: 1));
      zetSoort(anker, Kopiesoort.cd);
      onthoudOordeelVanPc(anker, _cdOordeel);
      stilteVan = (p) async => (stilste: -58.0, seconden: 200.0);
      bekendeStilte = (p) => (stilste: -58.0, seconden: 200.0);
    });
    tearDown(() {
      stilteVan = null;
      bekendeStilte = null;
      draaiVan = null;
      bekendeDraai = null;
      versies.wis();
      resetSoortenVoorToets();
      resetEchtheidVoorTest();
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    group('Draaimeter', () {
      Draaimeter meter(List<String> gemeten, Draai? uit, {String? bestand}) => Draaimeter(
          bestand: bestand,
          meting: (digitaal, kandidaat) async {
            gemeten.add('$digitaal|$kandidaat');
            return uit;
          });

      test('onthoudt op het geluid: verhuisd of opnieuw getagd is hetzelfde nummer', () async {
        final bestand = '${root.path}${sep}draaitafel.json';
        final kandidaat = schrijf('a.flac', _flac(hz: 48000, bits: 16, md5: 50));
        final gemeten = <String>[];
        final m = meter(gemeten, _plaat, bestand: bestand);
        expect(m.bekend(kandidaat), isNull);
        expect((await m.meet(anker, kandidaat))?.toeren, 33);
        expect((await m.meet(anker, kandidaat))?.toeren, 33);
        expect(gemeten, ['$anker|$kandidaat'], reason: 'één keer');
        final elders = schrijf('Up! (vinyl)${sep}02.flac', _flac(hz: 48000, bits: 16, md5: 50, tags: {'ALBUM': 'Up! (vinyl)'}));
        expect(m.bekend(elders), _plaat);
        expect(m.bekend(anker), isNull);
        // Na een herstart.
        await m.bewaar();
        final nieuw = meter(gemeten, null, bestand: bestand);
        await nieuw.laad();
        expect(nieuw.bekend(elders), _plaat);
        expect(gemeten, hasLength(1));
      });

      test('DE KERN: ook zonder controlesom in de kop — anders kwam een nep-vinyl zo binnen (Kalemba, 26-12-2026)', () async {
        // Even lang, en ze verschillen pas halverwege: het begin van een nummer is vaak stilte.
        List<int> klank(int b) => [...List.filled(200000, 0), ...List.filled(200000, b)];
        final kandidaat = schrijf('a.flac', _flac(hz: 48000, bits: 16, md5: null, klank: klank(1)));
        final ander = schrijf('b.flac', _flac(hz: 48000, bits: 16, md5: null, klank: klank(2)));
        final gemeten = <String>[];
        final m = meter(gemeten, _digitaal);
        expect((await m.meet(anker, kandidaat))?.soort, Draaisoort.digitaal);
        expect(gemeten, hasLength(1));
        final elders = schrijf('Up! (vinyl)${sep}03.flac',
            _flac(hz: 48000, bits: 16, md5: null, klank: klank(1), tags: {'ALBUM': 'Up! (vinyl)', 'COMMENT': 'x' * 5000}));
        expect(m.bekend(elders), _digitaal, reason: 'verhuisd en opnieuw getagd is hetzelfde geluid');
        expect(m.bekend(ander), isNull, reason: 'een ander nummer zonder controlesom krijgt niet zijn uitslag');
        final kort = schrijf('c.flac', _flac(hz: 48000, bits: 16, md5: null, klank: const []));
        expect(geluidsSleutel(kort), isNull, reason: 'een kop zonder geluid: die lijken allemaal op elkaar');
      });

      test('ook een .wv of .aiff: "B1.Joe Le Taxi" kwam van een plaat en ging er niet als vinyl bij (29-12-2026)', () async {
        Uint8List wv(int x) =>
            Uint8List.fromList([...'wvpk'.codeUnits, ...List.filled(200000, 0), ...List.filled(200000, x)]);
        final kandidaat = schrijf('B1.Joe Le Taxi.wv', wv(1));
        final gemeten = <String>[];
        final m = meter(gemeten, _plaat);
        expect((await m.meet(anker, kandidaat))?.soort, Draaisoort.plaat);
        expect((await m.meet(anker, kandidaat))?.soort, Draaisoort.plaat);
        expect(gemeten, hasLength(1), reason: 'onthouden, net als een FLAC');
        expect(m.bekend(schrijf('elders${sep}x.wv', wv(1))), _plaat);
        expect(m.bekend(schrijf('ander.wv', wv(2))), isNull);
        expect(m.bekend('${root.path}${sep}bestaat niet.wv'), isNull);
        expect(m.bekend(schrijf('leeg.wv', Uint8List(0))), isNull);
      });

      test('één tegelijk, en een bekend antwoord wacht niet op een lopende meting', () async {
        final a = schrijf('a.flac', _flac(hz: 48000, bits: 16, md5: 50));
        final b = schrijf('b.flac', _flac(hz: 48000, bits: 16, md5: 80));
        final wacht = Completer<void>();
        final gemeten = <String>[];
        final m = Draaimeter(meting: (digitaal, kandidaat) async {
          gemeten.add(kandidaat);
          if (kandidaat == b) await wacht.future;
          return _plaat;
        });
        await m.meet(anker, a);
        final lang = m.meet(anker, b), nogEens = m.meet(anker, b);
        expect((await m.meet(anker, a).timeout(const Duration(seconds: 2)))?.toeren, 33);
        wacht.complete();
        expect([await lang, await nogEens], [_plaat, _plaat]);
        expect(gemeten, [a, b], reason: 'twee keer gevraagd, één keer gemeten');
      });

      test('niet te meten wordt niet onthouden, en een kapot bestand breekt niets', () async {
        final bestand = '${root.path}${sep}draaitafel.json';
        File(bestand).writeAsStringSync('{"kapot');
        final gemeten = <String>[];
        final m = meter(gemeten, null, bestand: bestand);
        final kandidaat = schrijf('a.flac', _flac(hz: 48000, bits: 16, md5: 50));
        expect(await m.meet(anker, kandidaat), isNull);
        expect(await m.meet(anker, kandidaat), isNull);
        expect(gemeten, hasLength(2));
        expect(m.bekend(kandidaat), isNull);
        expect(await m.meet(anker, '${root.path}${sep}weg.flac'), isNull);
      });
    });

    group('bij binnenkomst', () {
      const bron = r'media\Shania Twain\Up! (2002)\Vinyl 01\02.flac';
      late String binnen;
      void meet(Draai? d) {
        draaiVan = (digitaal, p) async {
          expect(digitaal, anker, reason: 'altijd tegen je cd');
          return d;
        };
        bekendeDraai = (p) => p == binnen ? d : null;
      }

      setUp(() {
        binnen = schrijf('_keuring${sep}h${sep}02.flac', _flac(hz: 48000, bits: 16, sec: 201, md5: 50));
        onthoudOordeelVanPc(binnen, _cdOordeel);
      });

      test('DE KERN: een "vinyl" die digitaal is, komt er niet meer in als vinyl', () async {
        expect(versieplanVoor(File(binnen), anker, bron).soort, Kopiesoort.vinyl, reason: 'zo kwam Shania Twain binnen');
        meet(_digitaal);
        final regels = <String>[];
        expect(await merkVinylspoor(binnen, anker, bron, log: regels.add), isTrue);
        expect(versieplanVoor(File(binnen), anker, bron).soort, Kopiesoort.cd);
        expect(versieplanVoor(File(binnen), anker, bron).isVersie, isFalse);
        expect(regels.single, contains('noemt zich vinyl, maar is van geen plaat'));
      });

      test('een echte plaat komt binnen als vinyl, met het bewijs in het logboek', () async {
        meet(_plaat);
        final regels = <String>[];
        expect(await merkVinylspoor(binnen, anker, bron, log: regels.add), isFalse);
        expect(versieplanVoor(File(binnen), anker, bron).besluit, Versiebesluit.nieuweVersie);
        expect(versieplanVoor(File(binnen), anker, bron).soort, Kopiesoort.vinyl);
        expect(regels.single, contains('van een plaat op 33 toeren'));
      });

      test('gemeten zonder golf: geen vinyl', () async {
        meet(_geen);
        await merkVinylspoor(binnen, anker, bron);
        expect(versieplanVoor(File(binnen), anker, bron).soort, Kopiesoort.cd);
      });

      test('niet te meten, of geen cd om naast te leggen: zoals het was', () async {
        meet(null);
        expect(await merkVinylspoor(binnen, anker, bron), isFalse);
        expect(versieplanVoor(File(binnen), anker, bron).soort, Kopiesoort.vinyl);
        zetSoort(anker, Kopiesoort.studio);
        draaiVan = (digitaal, p) async => fail('een studio kan zelf van een plaat komen: daar meten we niet tegen');
        expect(await merkVinylspoor(binnen, anker, bron), isFalse);
      });

      test('een "studio" met de golf van een draaitafel is vinyl; van een officiële winkel wordt hij niet gemeten', () async {
        final studio = schrijf('_keuring${sep}s${sep}02.flac', _flac(hz: 96000, bits: 24, sec: 201, md5: 80));
        onthoudOordeelVanPc(studio, _hires);
        final gemeten = <String>[];
        draaiVan = (digitaal, p) async {
          gemeten.add(p);
          return _plaat;
        };
        final regels = <String>[];
        expect(await merkVinylspoor(studio, anker, r'x\Up! [24-96]\02.flac', log: regels.add), isTrue);
        expect(soortVoor(studio)?.soort, Kopiesoort.vinyl);
        expect(regels.single, contains('van een plaat op 33 toeren'));
        final winkel = schrijf('_keuring${sep}w${sep}02.flac',
            _flac(hz: 96000, bits: 24, sec: 201, md5: 90, tags: {'QOBUZTRACKID': '7'}));
        expect(await merkVinylspoor(winkel, anker, r'x\Up! [24-96]\02.flac'), isFalse);
        expect(gemeten, [studio]);
      });
    });

    group('de opruiming bij de start', () {
      String dubbel() => '${root.path}${sep}_dubbel';
      List<File> inDubbel() => [
            if (Directory(dubbel()).existsSync())
              for (final e in Directory(dubbel()).listSync(recursive: true))
                if (e is File && e.path.endsWith('.flac')) e,
          ];
      late String naast;
      void ernaast(Kopiesoort soort,
          {int hz = 48000,
          int bits = 16,
          Echtheidsoordeel oordeel = _cdOordeel,
          Map<String, String> tags = const {},
          String bron = ''}) {
        naast = schrijf('Up! (${soort.name})${sep}02.flac', _flac(hz: hz, bits: bits, sec: 201, md5: 50, tags: tags));
        onthoudOordeelVanPc(naast, oordeel);
        versies.voegToe(anker, Versie(pad: naast, soort: soort, persing: '', bron: bron, sindsMs: 1),
            ankerSoort: Kopiesoort.cd);
        zetSoort(naast, soort);
      }

      test('DE KERN: zij meet zelf niets — wat nog niet nagekeken is, blijft staan', () async {
        ernaast(Kopiesoort.vinyl);
        draaiVan = (digitaal, p) async => fail('niets meten: Saber ziet eerst de lijst');
        final r = await eenPerSoort(dubbel: dubbel());
        expect(r.naarDubbel, 0);
        expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
      });

      test('DE KERN: nagekeken en digitaal — naar _dubbel, ook 16/48, en je cd blijft het nummer', () async {
        ernaast(Kopiesoort.vinyl);
        bekendeDraai = (p) => p == naast ? _digitaal : null;
        final regels = <String>[];
        final r = await eenPerSoort(dubbel: dubbel(), log: regels.add);
        expect(r.naarDubbel, 1);
        expect(versies.versiesVan(anker), isEmpty);
        expect(leesHz(anker), 44100);
        expect(inDubbel(), hasLength(1));
        expect(regels.join('\n'), contains('zonder de golf van een draaitafel'));
      });

      test('nagekeken en van een plaat: een "studio" wordt vinyl, een vinyl blijft', () async {
        ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires);
        bekendeDraai = (p) => p == naast ? _plaat : null;
        final regels = <String>[];
        final r = await eenPerSoort(dubbel: dubbel(), log: regels.add);
        expect(r.vinylspoor, 1);
        expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
        expect(inDubbel(), isEmpty);
        expect(regels.join('\n'), contains('van een plaat op 33 toeren'));
        final nogEens = await eenPerSoort(dubbel: dubbel());
        expect(nogEens.naarDubbel + nogEens.vinylspoor, 0);
      });

      test('DE KERN: een bewezen plaat blijft vinyl, ook als hij even snel loopt als je "studio" (Happy Xmas, 26-12-2026)',
          () async {
        // Zijn "studio" was dezelfde vinylrip. De oude regel (even snel, en ergens stil) zette de echte vinyl opzij.
        for (final (draai, blijft) in [(_plaat, true), (null, false)]) {
          versies.wis();
          ernaast(Kopiesoort.vinyl, hz: 96000, bits: 24, oordeel: _hires);
          final vinyl = naast;
          ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires);
          // Een ander bestand, geen tweeling.
          schrijf('Up! (studio)${sep}02.flac', _flac(hz: 96000, bits: 24, sec: 202, md5: 90));
          bekendeDraai = (p) => p == vinyl ? draai : null;
          final r = await eenPerSoort(
              dubbel: dubbel(),
              stilte: (p) async => (stilste: -200.0, seconden: 200.0),
              uitlijning: (ref, p) async => (snelheid: ref == anker ? 1.004 : 1.0, hoe: 'twee metingen'));
          expect((r.nepVinyl, inDubbel().length), blijft ? (0, 0) : (1, 1));
          expect({for (final v in versies.versiesVan(anker)) v.soort}.contains(Kopiesoort.vinyl), blijft);
        }
      });

      test('gemeten zonder draaitafel: dan maakt groefruis er geen vinyl meer van (Upgrade U, 26-12-2026)', () async {
        for (final (draai, vinyl) in [(null, true), (_plaat, true), (_digitaal, false), (_geen, false)]) {
          versies.wis();
          ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires);
          bekendeDraai = (p) => p == naast ? draai : null;
          final regels = <String>[];
          await eenPerSoort(
              dubbel: dubbel(),
              log: regels.add,
              stilte: (p) async => (stilste: p == anker ? -89.0 : -61.0, seconden: 200.0));
          expect(regels.join('\n').contains('nu vinyl'), vinyl, reason: '$draai');
          expect(versies.versiesVan(anker).single.soort, vinyl ? Kopiesoort.vinyl : Kopiesoort.studio);
        }
      });

      test('DE KERN: wat van TIDAL komt, springt niet elke ronde heen en weer op zijn ruis (Snowman, 26-12-2026)',
          () async {
        ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires, tags: {'TIDAL_TRACK_ID': '169908941'});
        for (var ronde = 1; ronde <= 3; ronde++) {
          final r = await eenPerSoort(
              dubbel: dubbel(), stilte: (p) async => (stilste: p == anker ? -89.0 : -61.0, seconden: 200.0));
          expect((r.vinylspoor, r.tidalVinyl), (0, 0), reason: 'ronde $ronde');
          expect(versies.versiesVan(anker).single.soort, Kopiesoort.studio);
        }
      });

      test('de map zegt vinyl, de meting zegt digitaal: niet elke ronde opnieuw vinyl (A Whiter Shade)', () async {
        ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires, bron: r'x\Medusa [LP 24-96]\06.flac');
        for (final (draai, vinyl) in [(_digitaal, false), (_geen, false), (null, true)]) {
          bekendeDraai = (p) => p == naast ? draai : null;
          final r = await eenPerSoort(dubbel: dubbel());
          expect(r.bronVinyl, vinyl ? 1 : 0, reason: '$draai');
        }
      });

      test('DE KERN: twee vinyls naast elkaar — allebei gemeten voor er één weggaat (Hotel California, 26-12-2026)',
          () async {
        // Zijn etiketten stonden omgekeerd: de "studio" was de plaat, de "vinyl" (hogere resolutie) digitaal.
        ernaast(Kopiesoort.vinyl, hz: 176400, bits: 24, oordeel: _hires);
        final digitaal = naast;
        ernaast(Kopiesoort.studio, hz: 96000, bits: 24, oordeel: _hires);
        final plaat = naast;
        schrijf('Up! (studio)${sep}02.flac', _flac(hz: 96000, bits: 24, sec: 202, md5: 90));
        final bekend = <String, Draai>{};
        bekendeDraai = (p) => bekend[p];
        draaiVan = (cd, p) async => bekend[p] = p == plaat ? _plaat : _digitaal;
        expect(await keurVersie(anker, plaat, opruimen: () => eenPerSoort(dubbel: dubbel())),
            startsWith('Nagekeken: van een plaat'));
        await pumpEventQueue(times: 400);
        expect(bekend.keys.toSet(), {plaat, digitaal});
        expect(inDubbel(), isEmpty, reason: 'een studio en een vinyl: twee soorten, allebei blijven');
        expect({for (final v in versies.versiesVan(anker)) leesHz(v.pad): v.soort},
            {176400: Kopiesoort.studio, 96000: Kopiesoort.vinyl});
        // Zegt de proef "geen plaat", dan verdringt hij geen vinyl, en hoeft de andere niet gemeten.
        bekend.clear();
        draaiVan = (cd, p) async => bekend[p] = _digitaal;
        final studio = versies.versiesVan(anker).firstWhere((v) => v.soort == Kopiesoort.studio).pad;
        await keurVersie(anker, studio);
        expect(bekend.keys, [studio]);
      });

      test('nakijken op verzoek: meten, de zin terug, en dan pas de opruiming', () async {
        ernaast(Kopiesoort.vinyl);
        Draai? bekend;
        draaiVan = (digitaal, p) async {
          expect((digitaal, p), (anker, naast));
          return bekend = _digitaal;
        };
        bekendeDraai = (p) => p == naast ? bekend : null;
        var rondes = 0;
        Future<void> ruim() async {
          rondes++;
          await eenPerSoort(dubbel: dubbel());
        }

        expect(await keurVersie(anker, naast, opruimen: ruim), 'Nagekeken: geen plaat: hij loopt gelijk met je cd, '
            'zonder de golf van een draaitafel');
        await pumpEventQueue(times: 200);
        expect(rondes, 1);
        expect(versies.versiesVan(anker), isEmpty);
        expect(inDubbel(), hasLength(1));
        // Wat er niet (meer) bij hoort of niet te meten is, verandert niets.
        expect(await keurVersie(anker, naast, opruimen: ruim), 'Dat is geen versie (meer) van dit nummer');
        ernaast(Kopiesoort.vinyl);
        draaiVan = (digitaal, p) async => null;
        expect(await keurVersie(anker, naast, opruimen: ruim), 'Niet te meten naast je cd — er verandert niets');
        zetSoort(anker, Kopiesoort.studio);
        expect(await keurVersie(anker, naast, opruimen: ruim), 'Er staat geen cd naast om mee te vergelijken');
        draaiVan = null;
        expect(await keurVersie(anker, naast, opruimen: ruim), 'Dit toestel kan de draaitafelproef niet doen');
        await pumpEventQueue();
        expect(rondes, 1);
      });
    });
  });

  test('aangesloten: de pc meet, onthoudt en ruimt op; de route kan nakijken', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
    final main = bron('lib/main.dart');
    expect(main, contains(r"      final draaimeter = Draaimeter(bestand: '$appDir${Platform.pathSeparator}draaitafel.json');"));
    expect(main, contains('      await draaimeter.laad();\n      draaiVan = draaimeter.meet;\n'
        '      bekendeDraai = draaimeter.bekend;\n'));
    expect(bron('lib/lan/server.dart'),
        contains("      'keur' => await keurVersie(anker.path, v.path, opruimen: downloads?.naVinylNee),"));
  });
}

int leesHz(String pad) {
  final b = File(pad).readAsBytesSync();
  return (b[18] << 12) | (b[19] << 4) | (b[20] >> 4);
}
