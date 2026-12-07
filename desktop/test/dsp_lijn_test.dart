// Speaker & Room DSP, de weg van het profiel (Saber, 07-12-2026): de code op de lijn, de winkel op het toestel, en de
// omzetter op de pc. De kern: wat er uit de omzetter komt clipt niet, ook niet bij een sinus op 0 dBFS.
import 'dart:io';

import 'package:debridmusic/dsp.dart';
import 'package:debridmusic/dsp_winkel.dart';
import 'package:debridmusic/lan/transcode.dart';
import 'package:flutter_test/flutter_test.dart';

String? _ffmpeg() {
  for (final p in [r'C:\ffmpeg\bin\ffmpeg.exe', r'C:\Program Files\ffmpeg\bin\ffmpeg.exe', '/usr/bin/ffmpeg']) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

/// RMS en piek (dBFS) van [pad], vanaf 0,5 s, gemeten door ffmpeg zelf.
({double rms, double piek}) _meet(String ffmpeg, String pad) {
  final r = Process.runSync(ffmpeg, ['-hide_banner', '-nostats', '-i', pad, '-af', 'atrim=start=0.5,astats', '-f', 'null', '-']);
  double laatste(String sleutel) => double.parse(
      '${r.stderr}'.split('\n').where((l) => l.contains(sleutel)).last.trim().split(' ').last);
  return (rms: laatste('RMS level dB'), piek: laatste('Peak level dB'));
}

void main() {
  final standaard = {for (final p in standaardProfielen()) p.id: p};

  group('de code op de lijn', () {
    test('heen en terug geeft dezelfde keten, voor elk standaardprofiel', () {
      for (final p in standaardProfielen()) {
        final terug = profielUitCode(eqCode(p));
        expect(terug, isNotNull, reason: p.id);
        expect(lavfiKeten(terug!), lavfiKeten(p), reason: p.id);
        expect(werkelijkePreamp(terug), werkelijkePreamp(p), reason: p.id);
      }
      expect(isPuur(profielUitCode(eqCode(standaard[kPuurId]!))!), isTrue);
    });

    test('alleen veilige tekens: getallen, letters en ~ _ . -', () {
      for (final p in standaardProfielen()) {
        expect(RegExp(r'^[0-9A-Za-z~_.\-]+$').hasMatch(eqCode(p)), isTrue, reason: eqCode(p));
      }
    });

    test('alles wat niet klopt wordt geweigerd — er gaat nooit filtertekst naar ffmpeg', () {
      for (final fout in [
        null,
        '',
        '2~0~0~80',
        '1~x~0~80',
        '1~0~2~80',
        '1~0~0',
        '1~0~0~80~Z100_1_1',
        '1~0~0~80~P100_1',
        '1~0~0~80~P100_1_1,volume=10',
        '1~0~0~80~P100_1_1;rm',
        '1~0~0~80~PNaN_1_1',
        '1~0~0~80~P100_1_1~P100_1_1~P100_1_1~P100_1_1~P100_1_1~P100_1_1',
        '1~0~0~80~${'P100_1_1' * 60}',
        // Op zich leesbaar (nullen voor een getal), maar langer dan 400 tekens: geweigerd zonder te ontleden.
        '1~${'0' * 400}~0~80',
      ]) {
        expect(profielUitCode(fout), isNull, reason: '$fout');
      }
      expect(profielUitCode('1~${'0' * 30}~0~80'), isNotNull, reason: 'kort genoeg: gewoon gelezen');
    });

    test('getallen buiten hun grenzen worden begrensd', () {
      final p = profielUitCode('1~-99~1~500~P99999_99_0.001')!;
      expect(p.preamp, kPreampMin);
      expect(p.hoogdoorlaatHz, kHoogdoorlaatMax);
      expect(p.banden.first.hz, kHzMax);
      expect(p.banden.first.db, kGainMax);
      expect(p.banden.first.q, kQMin);
    });

    test('metEq hangt de code alleen aan een stroom van de pc; eqUitUrl en zonderEq lezen en halen hem eraf', () {
      const s = 'http://192.168.0.10:47820/stream/abc.flac?token=t&maxRate=48000';
      final met = metEq(s, '1~-2.50~0~80.0~P155.0_-2.20_1.500');
      expect(met, '$s&eq=1~-2.50~0~80.0~P155.0_-2.20_1.500');
      expect(eqUitUrl(met), '1~-2.50~0~80.0~P155.0_-2.20_1.500');
      expect(zonderEq(met), s);
      expect(metEq('http://x/stream/a.flac', '1~0~0~80.0'), 'http://x/stream/a.flac?eq=1~0~0~80.0');
      expect(zonderEq('http://x/stream/a.flac?eq=1~0~0~80.0'), 'http://x/stream/a.flac');
      expect(metEq(s, null), s);
      expect(metEq(r'D:\Muziek\a.flac', '1~0~0~80.0'), r'D:\Muziek\a.flac');
      expect(metEq('https://radio.example/stream.mp3', '1~0~0~80.0'), 'https://radio.example/stream.mp3');
      expect(eqUitUrl(r'D:\Muziek\a.flac'), isNull);
      expect(zonderEq(s), s);
    });

    test('dspAnders: een andere code, of van bestand naar stroom en terug; een ander plafond alleen niet', () {
      const bestand = r'D:\Muziek\a.flac';
      const lus = 'http://127.0.0.1:47820/stream/a.flac?token=t';
      expect(dspAnders(geopend: bestand, nu: '$lus&eq=1~0~0~80.0'), isTrue);
      expect(dspAnders(geopend: '$lus&eq=1~0~0~80.0', nu: bestand), isTrue);
      expect(dspAnders(geopend: '$lus&eq=1~0~0~80.0', nu: '$lus&eq=1~-1.00~0~80.0'), isTrue);
      expect(dspAnders(geopend: '$lus&eq=1~0~0~80.0', nu: '$lus&eq=1~0~0~80.0'), isFalse);
      expect(dspAnders(geopend: '$lus&maxRate=48000', nu: '$lus&maxRate=44100'), isFalse);
      expect(dspAnders(geopend: bestand, nu: bestand), isFalse);
      // Een andere bron, ook zonder code aan beide kanten: opnieuw openen.
      expect(dspAnders(geopend: bestand, nu: lus), isTrue);
      expect(dspAnders(geopend: lus, nu: bestand), isTrue);
    });
  });

  group('de omzetter', () {
    test('een EQ-recept heeft een eigen naam per keten, en dezelfde cachemap als zijn basis', () {
      final a = receptCast.metEq(lavfiKeten(standaard['kef_bureau']!)!);
      final b = receptCast.metEq(lavfiKeten(standaard['amp_passief']!)!);
      expect(a.naam, isNot(receptCast.naam));
      expect(a.naam, isNot(b.naam));
      expect(receptCast.metEq(lavfiKeten(standaard['kef_bureau']!)!).naam, a.naam);
      expect(a.basis, receptCast.naam);
      expect(receptStroom.metEq('x').basis, receptStroom.naam);
      expect(a.compressie, receptCast.compressie);
      expect(a.zonderHoes, receptCast.zonderHoes);
    });

    test('de EQ staat vóór het herbemonsteren, en bij 16 bit komt de dither erna', () {
      final keten = lavfiKeten(standaard['kef_bureau']!)!;
      List<String> af(int bits) {
        final a = omzetArgumenten(
            bronPad: 'in.flac', doelPad: 'uit.tmp', maxSampleRate: 44100, maxBits: bits, recept: receptCast.metEq(keten));
        return a[a.indexOf('-af') + 1].split(',');
      }

      final zestien = af(16);
      expect(zestien.first, 'aformat=sample_fmts=dbl');
      expect(zestien.last, startsWith('aresample=44100'));
      expect(zestien.last, endsWith(':out_sample_fmt=s16:dither_method=triangular_hp'));
      expect(af(24).last, 'aresample=44100:filter_size=256');
      final zonder = omzetArgumenten(
          bronPad: 'in.flac', doelPad: 'uit.tmp', maxSampleRate: 44100, maxBits: 24, recept: receptCast);
      expect(zonder[zonder.indexOf('-af') + 1], 'aresample=44100:filter_size=256');
    });

    test('DE KERN: een sinus op 0 dBFS door de omzetter — er clipt niets, en de EQ klinkt zoals de app rekent', () {
      final ffmpeg = _ffmpeg();
      if (ffmpeg == null) {
        markTestSkipped('geen ffmpeg op dit toestel');
        return;
      }
      final map = Directory.systemTemp.createTempSync('dsp_lijn_');
      addTearDown(() => map.deleteSync(recursive: true));
      for (final (profiel, hz, bits) in [
        (standaard['amp_passief']!, 50.0, 24),
        (standaard['kef_bureau']!, 1800.0, 16),
        (standaard['sonos_move']!, 9000.0, 24),
      ]) {
        final bron = '${map.path}${Platform.pathSeparator}bron_$hz.wav';
        // Een volle sinus: amplitude 1,0 (0 dBFS piek), 44,1 kHz, 24 bit.
        final maak = Process.runSync(ffmpeg, [
          '-hide_banner', '-y', '-f', 'lavfi', '-i', 'aevalsrc=sin(2*PI*$hz*t):s=44100:d=1.5',
          '-c:a', 'pcm_s24le', bron,
        ]);
        expect(maak.exitCode, 0, reason: '${maak.stderr}');
        final doel = '${map.path}${Platform.pathSeparator}uit_$hz.flac';
        final keten = lavfiKeten(profiel)!;
        final r = Process.runSync(
            ffmpeg,
            omzetArgumenten(
                bronPad: bron, doelPad: doel, maxSampleRate: 44100, maxBits: bits, recept: receptCast.metEq(keten)));
        expect(r.exitCode, 0, reason: '${profiel.id}: ${r.stderr}');
        final voor = _meet(ffmpeg, bron), na = _meet(ffmpeg, doel);
        expect(na.piek, lessThanOrEqualTo(-0.9), reason: '${profiel.id} bij $hz Hz: piek ${na.piek} dBFS');
        expect(na.rms - voor.rms, closeTo(curveDb(profiel, hz, fs: 44100) + werkelijkePreamp(profiel), 0.15),
            reason: '${profiel.id} bij $hz Hz');
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('de winkel van dit toestel', () {
    late Directory map;
    setUp(() => map = Directory.systemTemp.createTempSync('dsp_winkel_'));
    tearDown(() => map.deleteSync(recursive: true));
    DspWinkel nieuw() => DspWinkel(bestand: File('${map.path}${Platform.pathSeparator}dsp.json'));

    test('niets gekozen = Pure = geen code; een profiel geeft een code; Bypass en bit-perfect niet', () {
      final w = nieuw();
      const u = 'uit:auto';
      expect(w.profielVoor(u).id, kPuurId);
      expect(w.codeVoor(u), isNull);
      w.koppel(u, 'kef_bureau');
      expect(w.codeVoor(u), eqCode(standaard['kef_bureau']!));
      w.zetBypass(true);
      expect(w.codeVoor(u), isNull);
      w.zetBypass(false);
      w.zetStand(u, VolumeStand.bitPerfect);
      expect(w.codeVoor(u), isNull);
      w.zetStand(u, VolumeStand.vast);
      expect(w.codeVoor(u), isNotNull, reason: 'vast 100 % houdt de EQ');
      expect(w.codeVoor('spk:anders'), isNull, reason: 'elk apparaat zijn eigen profiel');
      w.dispose();
    });

    test('een eigen profiel wissen: wie het gebruikte valt terug op Pure; de vier standaard blijven altijd', () {
      final w = nieuw();
      final id = w.nieuwProfiel('Kamer', van: standaard['sonos_move']);
      w.koppel('spk:kef', id);
      expect(w.profielVoor('spk:kef').naam, 'Kamer');
      w.wis(id);
      expect(w.profielVoor('spk:kef').id, kPuurId);
      w.wis('kef_bureau');
      expect(w.profiel('kef_bureau'), isNotNull);
      w.dispose();
    });

    test('terug naar standaard zet de waarden van Saber terug', () {
      final w = nieuw();
      w.bewaarProfiel(standaard['kef_bureau']!.kopie(preamp: -6));
      expect(w.profiel('kef_bureau')!.preamp, -6);
      w.terugNaarStandaard('kef_bureau');
      expect(w.profiel('kef_bureau'), standaard['kef_bureau']);
      w.dispose();
    });

    test('bewaren en weer laden verandert niets; een kapot bestand geeft gewoon de standaard', () async {
      final w = nieuw();
      w.koppel('uit:auto', 'amp_passief');
      w.zetStand('uit:auto', VolumeStand.vast);
      w.zetUitgang('wasapi/{abc}');
      w.onthoudSonosOrigineel('spk:move', (bas: 2, treble: -1, loudness: true));
      w.onthoudSonosOrigineel('spk:move', (bas: 9, treble: 9, loudness: false));
      await w.bewaar();
      final terug = nieuw();
      await terug.laad();
      expect(terug.profielVoor('uit:wasapi/{abc}').id, kPuurId);
      expect(terug.profielVoor('uit:auto').id, 'amp_passief');
      expect(terug.standVoor('uit:auto'), VolumeStand.vast);
      expect(terug.uitgang, 'wasapi/{abc}');
      expect(terug.sonosOrigineel('spk:move'), (bas: 2, treble: -1, loudness: true), reason: 'alleen de eerste keer');
      expect([for (final p in terug.profielen.take(4)) p.id], [kPuurId, 'kef_bureau', 'amp_passief', 'sonos_move']);
      File('${map.path}${Platform.pathSeparator}dsp.json').writeAsStringSync('{kapot');
      final kapot = nieuw();
      await kapot.laad();
      expect(kapot.profielen.length, 4);
      expect(kapot.codeNu, isNull);
      w.dispose();
      terug.dispose();
      kapot.dispose();
    });
  });

  group('in de broncode', () {
    final server = File('lib/lan/server.dart').readAsStringSync();
    final cast = File('lib/lan/cast_manager.dart').readAsStringSync();

    test('de server bouwt de keten zelf uit de getallen, en leest eq= nergens anders', () {
      expect(server, contains("profielUitCode(req.uri.queryParameters['eq'])"));
      expect("queryParameters['eq']".allMatches(server).length, 1);
    });

    test('een Sonos krijgt nooit een bewerkte stroom', () {
      expect(cast, contains('r.isSonos || !_transcoder.available ? null'));
    });

    test('de speler haalt volume en gelijk volume uit de stand (bit-perfect = 100 en 0 dB)', () {
      final speler = File('lib/player.dart').readAsStringSync();
      expect(speler, contains('double get _volumeUit => volumeVoorStand(_stand, volume: _volume, gedempt: _gedempt);'));
      expect(speler, contains('final db = luidheidVoorStand(_stand, w?.db ?? 0.0);'));
      expect(speler, contains('final db = luidheidVoorStand(_stand, b.db);'));
      // Elke plek die gelijk volume op een getal zet (ook de tweede speler van voorproef en versiewissel), gaat langs
      // luidheidVoorStand; alleen 0 mag rechtstreeks.
      final zetten = RegExp(r"setProperty\('replaygain-fallback', (.+?)\);").allMatches(speler).map((m) => m.group(1)!);
      for (final z in zetten) {
        expect(z == "'0'" || z == "'0.00'" || z.startsWith('db.') || z.startsWith('luidheidVoorStand('), isTrue, reason: z);
      }
      expect(zetten.where((z) => z.startsWith('luidheidVoorStand(')).length, 2);
    });
  });
}
