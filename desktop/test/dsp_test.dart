// Speaker & Room DSP, de rekenkant (Saber, 07-12-2026): de vier profielen, de auto-headroom op de top van de hele curve,
// en — het belangrijkste — dat de curve die de app tekent en waarop hij de preamp rekent, dezelfde is als wat ffmpeg en
// mpv (dezelfde libavfilter) er werkelijk van maken.
import 'dart:io';

import 'package:debridmusic/dsp.dart';
import 'package:flutter_test/flutter_test.dart';

String? _ffmpeg() {
  for (final p in [r'C:\ffmpeg\bin\ffmpeg.exe', r'C:\Program Files\ffmpeg\bin\ffmpeg.exe', '/usr/bin/ffmpeg']) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

/// RMS (dBFS) van een sinus van [hz] na [keten] (of zonder), gemeten door ffmpeg zelf. Het begin wordt overgeslagen,
/// zodat het inslingeren van de filters niet meetelt.
double _rms(String ffmpeg, double hz, String? keten, {int fs = 48000}) {
  final af = [if (keten != null) keten, 'atrim=start=0.5', 'astats'].join(',');
  final r = Process.runSync(ffmpeg, [
    '-hide_banner', '-nostats',
    '-f', 'lavfi', '-i', 'sine=frequency=$hz:sample_rate=$fs:duration=1.5',
    '-af', af, '-f', 'null', '-',
  ]);
  final regels = '${r.stderr}'.split('\n').where((l) => l.contains('RMS level dB')).toList();
  return double.parse(regels.last.trim().split(' ').last);
}

void main() {
  final standaard = {for (final p in standaardProfielen()) p.id: p};

  group('de vier profielen van Saber', () {
    test('Pure doet niets: geen keten, preamp 0', () {
      final p = standaard[kPuurId]!;
      expect(isPuur(p), isTrue);
      expect(lavfiKeten(p), isNull);
      expect(werkelijkePreamp(p), 0);
      expect(mpvAf(lavfiKeten(p)), '');
    });

    test('KEF-bureau: jouw −2,5 dB volstaat (top ≈ +1,0 dB vraagt −2,0)', () {
      final p = standaard['kef_bureau']!;
      final top = curveTop(p);
      expect(top, greaterThan(0.95));
      expect(top, lessThan(1.5));
      expect(werkelijkePreamp(p), -2.5);
      expect(preampAutomatisch(p), isFalse);
    });

    test('DE KERN: de passieve LS50 (+1,8 dB) en de Sonos Move (+1,0 dB) zakken verder dan opgegeven', () {
      final amp = standaard['amp_passief']!;
      expect(curveTop(amp), greaterThanOrEqualTo(1.8));
      expect(werkelijkePreamp(amp), lessThanOrEqualTo(-2.8), reason: 'jij schreef −2,5; de laagste wint');
      expect(preampAutomatisch(amp), isTrue);
      final move = standaard['sonos_move']!;
      expect(werkelijkePreamp(move), lessThanOrEqualTo(-2.0));
      expect(preampAutomatisch(move), isTrue);
    });

    test('elk profiel blijft na de preamp minstens 1 dB onder nul, overal', () {
      for (final p in standaardProfielen().where((p) => !isPuur(p))) {
        final g = werkelijkePreamp(p);
        for (final fs in [44100.0, 48000.0, 96000.0]) {
          for (final f in kMeetpunten) {
            expect(curveDb(p, f, fs: fs) + g, lessThanOrEqualTo(-kHeadroomMarge + 1e-9), reason: '${p.id} bij $f Hz');
          }
        }
      }
    });
  });

  group('auto-headroom', () {
    test('overlappende boosts tellen op: de top ligt boven de grootste losse boost', () {
      final p = DspProfiel(id: 'x', naam: 'x', banden: [
        const EqBand(soort: FilterSoort.peaking, hz: 1000, db: 3, q: 0.7, aan: true),
        const EqBand(soort: FilterSoort.peaking, hz: 1400, db: 3, q: 0.7, aan: true),
        ...legeBanden().skip(2),
      ]);
      expect(curveTop(p), greaterThan(4.5), reason: 'twee keer +3 dB vlak naast elkaar');
      expect(werkelijkePreamp(p), lessThan(-5.5));
    });

    test('alleen dempen: geen extra marge, jouw preamp blijft', () {
      final p = DspProfiel(id: 'x', naam: 'x', preamp: -1, banden: [
        const EqBand(soort: FilterSoort.peaking, hz: 155, db: -3, q: 1.5, aan: true),
        ...legeBanden().skip(1),
      ]);
      expect(werkelijkePreamp(p), -1);
    });

    test('een band op 0 dB of uit telt niet mee', () {
      final p = DspProfiel(id: 'x', naam: 'x', banden: [
        const EqBand(soort: FilterSoort.peaking, hz: 155, db: 6, q: 1.5, aan: false),
        const EqBand(soort: FilterSoort.peaking, hz: 500, db: 0, q: 1, aan: true),
        ...legeBanden().skip(2),
      ]);
      expect(isPuur(p), isTrue);
      expect(lavfiKeten(p), isNull);
    });

    test('de hoogdoorlaat is 24 dB/oct Linkwitz-Riley: −6 dB op zijn frequentie, −24 dB een octaaf lager', () {
      expect(hoogdoorlaatDb(80, 80), closeTo(-6.02, 0.05));
      expect(hoogdoorlaatDb(80, 40), closeTo(-24.1, 0.6));
      expect(hoogdoorlaatDb(80, 1000), closeTo(0, 0.01));
      final p = standaard[kPuurId]!.kopie(hoogdoorlaatAan: true);
      expect(isPuur(p), isFalse, reason: 'een hoogdoorlaat alleen is ook een bewerking');
      expect(lavfiKeten(p), contains('highpass=f=80.0:t=q:w=0.707107,highpass=f=80.0:t=q:w=0.707107'));
      expect(werkelijkePreamp(p), 0, reason: 'een hoogdoorlaat versterkt nergens');
    });
  });

  group('de keten', () {
    test('64-bit vooraan, preamp als eerste filter, dan de banden', () {
      final k = lavfiKeten(standaard['kef_bureau']!)!;
      expect(k.startsWith('aformat=sample_fmts=dbl,volume=volume=-2.50dB:precision=double,'), isTrue, reason: k);
      expect(k, contains('equalizer=f=155.0:t=q:w=1.5000:g=-2.20'));
      expect(k, contains('equalizer=f=1800.0:t=q:w=1.2000:g=1.00'));
      expect(lavfiKeten(standaard['amp_passief']!), contains('bass=f=65.0:t=q:w=0.5657:g=1.80'));
      expect(lavfiKeten(standaard['sonos_move']!), contains('treble=f=7000.0:t=q:w=0.4950:g=1.00'));
      expect(mpvAf(k), 'lavfi=[$k]');
    });

    test('heen en terug door JSON verandert niets; een kapot profiel valt terug op vijf banden', () {
      for (final p in standaardProfielen()) {
        expect(DspProfiel.vanJson(p.toJson()), p);
      }
      final half = DspProfiel.vanJson({'id': 'h', 'naam': ' ', 'preamp': 9, 'banden': []})!;
      expect(half.banden.length, kDspBanden);
      expect(half.preamp, 0, reason: 'een positieve preamp kan clippen');
      expect(half.naam, 'Profiel');
      expect(DspProfiel.vanJson({'naam': 'zonder id'}), isNull);
    });
  });

  test('volume en gelijk volume per stand: bit-perfect raakt niets aan, ook gedempt niet', () {
    expect(volumeVoorStand(VolumeStand.bitPerfect, volume: 40, gedempt: false), 100);
    expect(volumeVoorStand(VolumeStand.bitPerfect, volume: 40, gedempt: true), 100);
    expect(volumeVoorStand(VolumeStand.vast, volume: 40, gedempt: false), 100);
    expect(volumeVoorStand(VolumeStand.vast, volume: 40, gedempt: true), 25);
    expect(volumeVoorStand(VolumeStand.normaal, volume: 40, gedempt: false), 40);
    expect(volumeVoorStand(VolumeStand.normaal, volume: 40, gedempt: true), 10);
    expect(luidheidVoorStand(VolumeStand.bitPerfect, -6.2), 0.0);
    expect(luidheidVoorStand(VolumeStand.vast, -6.2), -6.2);
    expect(luidheidVoorStand(VolumeStand.normaal, -6.2), -6.2);
  });

  test('DE MAATSTAF: wat de app rekent is wat ffmpeg doet (±0,1 dB)', () {
    final ffmpeg = _ffmpeg();
    if (ffmpeg == null) {
      markTestSkipped('geen ffmpeg op dit toestel');
      return;
    }
    final profielen = [
      standaard['kef_bureau']!,
      standaard['amp_passief']!,
      standaard['sonos_move']!.kopie(hoogdoorlaatAan: true, hoogdoorlaatHz: 60),
    ];
    for (final p in profielen) {
      final keten = lavfiKeten(p)!;
      final g = werkelijkePreamp(p);
      for (final hz in [50.0, 130.0, 500.0, 1800.0, 9000.0]) {
        final verschil = _rms(ffmpeg, hz, keten) - _rms(ffmpeg, hz, null);
        expect(verschil, closeTo(curveDb(p, hz) + g, 0.1), reason: '${p.id} bij $hz Hz');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
