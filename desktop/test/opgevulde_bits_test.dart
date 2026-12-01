// Opgevulde bits (30-11-2026).
//
// Een vinylrip van Cutting Crew "(I Just) Died In Your Arms" stond in Nu speelt als "FLAC · 32/384". Gemeten: 226 van de
// 280 seconden hebben acht lege bits onderaan, alleen de fades en weggepoetste tikken gebruiken 32 bit — de opname is 24
// bit. Over alle samples samen telde één bewerkt sample al. Saber: "Hou hem bij, maar toon enkel wat het echt is".
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/blijvende_jacht.dart';
import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_meter.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/ffmpeg.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/versies.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> seconden(Map<int, int> aantal) => [
      for (final e in aantal.entries) ...List.filled(e.value, e.key),
    ];

/// Een 24-bit opname in een 32-bit bestand, zoals de nieuwe meter hem meet.
const opgevuld = Echtheidsoordeel(
  bits: Bitdiepte.spreektNietTegen,
  boven: Bovenband.vol,
  band: Bandbreedte.doorlopend,
  gebruikteBits: 24,
  vensters: 700,
  kern: true,
);

void main() {
  group('kernBits: de diepte van het grootste deel van het nummer', () {
    test('Cutting Crew: 226 seconden 24, 53 seconden 32 (fades, tikken) → 24', () {
      expect(kernBits(seconden({24: 226, 32: 53, 31: 1}), 32), 24);
    });

    test('elke seconde 32 (Tasmin Archer, Bruno Mars, Fleetwood Mac …) → blijft 32', () {
      expect(kernBits(seconden({32: 280}), 32), 32);
    });

    test('de meerderheid telt: 130 seconden 24 tegen 80 seconden 32 → 24, omgekeerd → 32', () {
      expect(kernBits(seconden({24: 130, 32: 80}), 32), 24);
      expect(kernBits(seconden({24: 80, 32: 130}), 32), 32);
    });

    test('precies de helft volstaat; één seconde minder niet', () {
      expect(kernBits(seconden({24: 100, 32: 100}), 32), 24);
      expect(kernBits(seconden({24: 99, 32: 100}), 32), 32);
    });

    test('stille seconden tellen niet mee', () {
      expect(kernBits(seconden({0: 400, 24: 50, 32: 10}), 32), 24);
      expect(kernBits(seconden({0: 50}), 32), 32);
      expect(kernBits(const [], 24), 24);
    });

    test('nooit tot 16 of lager: een 16-bit opname met 24-bit fades blijft over alle samples gemeten', () {
      expect(kernBits(seconden({16: 200, 24: 30}), 24), 24);
      expect(kernBits(seconden({14: 200, 24: 30}), 24), 24);
    });

    test('nooit hoger dan over alle samples samen', () {
      expect(kernBits(seconden({24: 10}), 24), 24);
      expect(kernBits(seconden({24: 10}), 20), 20);
    });
  });

  group('toonBits: wat de badge zegt', () {
    test('een 24-bit opname in een 32-bit bestand heet 24', () {
      expect(toonBits(opgevuld, 32), 24);
    });

    test('echt overal 32 blijft 32', () {
      const o = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 32);
      expect(toonBits(o, 32), 32);
    });

    test('opgeblazen houdt zijn kop — het amber merk zegt de 16 al', () {
      const o = Echtheidsoordeel(
          bits: Bitdiepte.opgeblazen, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16);
      expect(toonBits(o, 24), 24);
      expect(echteResolutie(o, kopSampleRate: 96000, kopBits: 24), '16/96');
    });

    test('een cd, en een ongemeten bestand: de kop', () {
      const cd = Echtheidsoordeel(
          bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16);
      expect(toonBits(cd, 16), 16);
      expect(toonBits(null, 32), 32);
      const zonderBits = Echtheidsoordeel(bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend);
      expect(toonBits(zonderBits, 32), 32);
    });

    test('nooit hoger dan de kop', () {
      expect(toonBits(opgevuld, 16), 16);
      expect(toonBits(opgevuld, 24), 24);
    });

    test('ook een 20-bit opname in 24 bit heet wat ze is', () {
      const o = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 20);
      expect(toonBits(o, 24), 20);
    });
  });

  group('de meting: wegen en het merk ernaast', () {
    test('opvulling weegt niet: een opgevulde 24/384 is even zwaar als een echte 24/384', () {
      const echt24 = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 24);
      final w = echteWaarden(opgevuld, kopSampleRate: 384000, kopBits: 32);
      expect((w.bits, w.rate, w.uitLossy), (24, 384000, false));
      expect(echteCapaciteit(opgevuld, kopSampleRate: 384000, kopBits: 32),
          echteCapaciteit(echt24, kopSampleRate: 384000, kopBits: 24));
    });

    test('opvulling alleen is geen tegenspraak: geen amber merk, de badge zegt het zelf', () {
      expect(echteResolutie(opgevuld, kopSampleRate: 384000, kopBits: 32), isNull);
    });

    test('een muur rond 20 kHz krijgt nog altijd zijn vraag, ook als de bits opgevuld zijn', () {
      const o = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.vol,
          band: Bandbreedte.vermoedelijk,
          gebruikteBits: 24,
          afkapHz: 20900,
          kern: true);
      expect(echteResolutie(o, kopSampleRate: 192000, kopBits: 32), 'tot 20,9 kHz?');
    });

    test('opgeschaald én opgevuld: de waarheid in één merk', () {
      const o = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.leeg, band: Bandbreedte.doorlopend, gebruikteBits: 24, kern: true);
      expect(echteResolutie(o, kopSampleRate: 192000, kopBits: 32), '24/44.1');
    });
  });

  group('bewaren en opnieuw meten', () {
    test('kern reist mee in json, ook na bewezenDoor', () {
      final terug = Echtheidsoordeel.fromJson(opgevuld.toJson())!;
      expect(terug.kern, isTrue);
      expect(terug.gebruikteBits, 24);
      expect(opgevuld.bewezenDoor('je cd').kern, isTrue);
      final oud = Map<String, dynamic>.from(opgevuld.toJson())..remove('kern');
      expect(Echtheidsoordeel.fromJson(oud)!.kern, isFalse);
    });

    test('mistKern: alleen een bestand van meer dan 24 bits, nog over alle samples gemeten', () {
      const oud32 = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 32);
      expect(oud32.mistKern(32), isTrue);
      expect(oud32.mistKern(24), isFalse);
      const nieuw32 = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 32, kern: true);
      expect(nieuw32.mistKern(32), isFalse);
      const oud24 = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 24);
      expect(oud24.mistKern(32), isFalse);
      const niets = Echtheidsoordeel(bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.onbekend);
      expect(niets.mistKern(32), isFalse);
    });

    test('de veger meet zo een bestand opnieuw, en de meter zet kern', () {
      final veger = File('lib/echtheid_veger.dart').readAsStringSync();
      expect(veger, contains('|| o.mistKern(t.bitsPerSample) || o.mistStreng;'));
      final meter = File('lib/echtheid_meter.dart').readAsStringSync();
      expect(meter, contains('  final gebruikt = kernBits(dieptes, _diepteVan(masker));\n'));
      expect(meter, contains('    spiegel: spiegel?.uitslag,\n    kern: true,\n  );'));
    });
  });

  group('waar je het ziet', () {
    setUp(resetEchtheidVoorTest);
    tearDown(resetEchtheidVoorTest);

    Track vinyl() => Track(
          path: r'D:\Muziek\Cutting Crew (vinyl)\(I Just) Died In Your Arms.flac',
          title: '(I Just) Died In Your Arms',
          artist: 'Cutting Crew',
          album: 'Broadcast',
          isFlac: true,
          sampleRate: 384000,
          bitsPerSample: 32,
        );

    test('de versielijst: "Vinyl · 24/384"', () {
      final t = vinyl();
      final v = VersieInfo(track: t, soort: Kopiesoort.vinyl);
      expect(v.label, 'Vinyl · 32/384', reason: 'nog niet gemeten: de kop');
      onthoudOordeelVanPc(t.path, opgevuld);
      expect(v.label, 'Vinyl · 24/384');
      expect(VersieInfo(track: t, soort: null, anker: true).label, '24/384', reason: 'een anker zonder soort');
      expect(toonBitsVoor(t.path, 32), 24);
    });

    test('de jacht: "echt 24/384"', () {
      final t = vinyl();
      onthoudOordeelVanPc(t.path, opgevuld);
      expect(jachtZin(t, null, Jachtbewijs.top, nu: DateTime(2026, 11, 30)), startsWith('Bewezen het beste: echt 24/384,'));
    });

    test('de badge in Nu speelt, de versies van een plaat en de zonekaart lezen de gemeten diepte', () {
      final m = File('lib/main.dart').readAsStringSync();
      expect(m, contains("      '\${depthRateLabel(sampleRate: t.sampleRate, bitsPerSample: toonBits(o, t.bitsPerSample))}',\n"));
      expect(m, contains('  final echt = toonBitsVoor(t.path, t.bitsPerSample);\n'
          '  final bits = g.bits > 0 && g.bits < echt ? g.bits : echt;\n'));
      expect(m, contains('bitsPerSample: toonBitsVoor(x.versie.track.path, x.versie.track.bitsPerSample)),\n'));
      expect(m, contains('depthRateLabel(sampleRate: t.sampleRate, bitsPerSample: toonBitsVoor(t.path, t.bitsPerSample)),\n'));
      final s = File('lib/lan/server.dart').readAsStringSync();
      expect(s, contains('(ext: t.ext, rate: t.sampleRate, bits: toonBitsVoor(t.path, t.bitsPerSample));\n'));
    });
  });

  // Op echte audio, met echte ffmpeg (de bouwstraat heeft /usr/bin/ffmpeg): een 32-bit FLAC waarvan alleen het begin en
  // het eind 32 bit gebruiken, zoals de fades van de Cutting Crew-rip.
  group('op echte audio', () {
    final ffmpeg = Ffmpeg().pad;
    late Directory map;
    setUpAll(() => map = Directory.systemTemp.createTempSync('opgevulde_bits_'));
    tearDownAll(() {
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    /// 12 s ruis op 96 kHz in 32 bit; de seconden in [vol] gebruiken alle 32 bits, de rest heeft acht lege bits onderaan.
    Future<File> maak(String naam, bool Function(int seconde) vol) async {
      const sr = 96000, duur = 12;
      final rnd = math.Random(7);
      final pcm = Int32List(sr * duur * 2);
      for (var i = 0; i < pcm.length; i++) {
        final v = ((rnd.nextDouble() * 2 - 1) * 0.3 * 2147483647).round();
        pcm[i] = vol(i ~/ (sr * 2)) ? v : v & ~0xff;
      }
      final raw = File('${map.path}${Platform.pathSeparator}$naam.raw')..writeAsBytesSync(pcm.buffer.asUint8List());
      final f = File('${map.path}${Platform.pathSeparator}$naam.flac');
      final r = await Process.run(ffmpeg!, [
        '-v', 'error', '-y', //
        '-f', 's32le', '-ar', '$sr', '-ac', '2', '-i', raw.path,
        '-c:a', 'flac', '-sample_fmt', 's32', '-bits_per_raw_sample', '32', '-strict', 'experimental',
        f.path,
      ]);
      if (r.exitCode != 0) throw StateError('ffmpeg maakte $naam niet: ${r.stderr}');
      return f;
    }

    Future<Echtheidsoordeel?> meet(File f) =>
        meetHeelBestand(exe: ffmpeg!, pad: f.path, kopSampleRate: 96000, kopBits: 32, duurSeconden: 12);

    test('32 bit alleen in de eerste 2 en de laatste seconde: 24, en de badge zegt 24/96', () async {
      final o = (await meet(await maak('fades', (s) => s < 2 || s >= 11)))!;
      expect(o.kern, isTrue);
      expect(o.bits, Bitdiepte.spreektNietTegen);
      expect(o.gebruikteBits, 24);
      expect(toonBits(o, 32), 24);
      expect(o.integriteit, Integriteit.klopt);
    }, skip: ffmpeg == null ? 'geen ffmpeg' : false);

    test('elke seconde 32 bit: blijft 32', () async {
      final o = (await meet(await maak('vol', (s) => true)))!;
      expect(o.kern, isTrue);
      expect(o.gebruikteBits, 32);
      expect(toonBits(o, 32), 32);
    }, skip: ffmpeg == null ? 'geen ffmpeg' : false);
  });
}
