// De strenge meting (01-12-2026), na de strenge scan van 3572 bestanden op 30-11:
// a. een loodrechte klif in een hi-res bestand is bewezen lossy, ook met ruis erboven ([lossyKlif]);
// b. de bovenband (boven 24,5 kHz) ook op de mediaan;
// c. een "vinylrip" met zo'n klif en digitale stilte erboven is geen plaat ([vinylTegengesproken]);
// d. de mediaan ook bij een cd (muur_mediaan_test.dart);
// e. de nakijker per bestand, en de jacht kent zijn oordelen (studio_op_tidal_test.dart);
// f. ook WavPack, APE, AIFF … meten ([EchtheidVeger.meetbaar]);
// en "de 8 houden": echte hi-res volgens de meting blijft, ook als TIDAL alleen cd heeft ([echteHiresInhoud]).
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_meter.dart';
import 'package:debridmusic/echtheid_veger.dart';
import 'package:debridmusic/ffmpeg.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Banden van 50 Hz tot Nyquist, met [niveau] per frequentie (dB).
Float64List spectrum(int sr, double Function(double f) niveau) =>
    Float64List.fromList([for (var k = 0; k < (sr / 2 / 50).floor(); k++) niveau(k * 50.0)]);

Echtheidsoordeel meet(Float64List gemiddeld, {Float64List? mediaan, int sr = 192000, int bits = 24, int luid = 400}) =>
    oordeelVol(
      s: Spectrumstaat(sampleRate: sr, bandHz: 50, gemiddeld: gemiddeld, p95: gemiddeld, luid: luid, mediaan: mediaan ?? gemiddeld),
      kopSampleRate: sr,
      kopBits: bits,
      gebruikteBits: bits,
      nietNulSamples: 5000000,
    );

/// Muziek op -20 dB tot [tot], dan loodrecht naar [erboven] (een mp3/aac).
Float64List klif(int sr, double tot, {double erboven = -120}) => spectrum(sr, (f) => f < tot ? -20 : erboven);

/// Echte hi-res: vlak tot 20 kHz, dan 1 dB per kHz zachter — geen rand, en inhoud tot ver boven 24,5 kHz.
Float64List echt(int sr) => spectrum(sr, (f) => f < 20000 ? -20 : -20 - (f - 20000) / 1000);

void main() {
  group('a. de klif van een lossy encoder', () {
    test('loodrecht op 19 kHz met niets erboven: gevonden, en in een 24/192 bewezen lossy', () {
      final s = Spectrumstaat(sampleRate: 192000, bandHz: 50, gemiddeld: klif(192000, 19000), p95: klif(192000, 19000), luid: 400);
      final k = lossyKlif(s, s.db(500, 5000)!)!;
      expect(k.hz, inInclusiveRange(18500, 19300), reason: 'het midden van de overgang, binnen een halve kHz');
      expect(k.db, greaterThanOrEqualTo(klifDb));
      expect(k.na, lessThanOrEqualTo(klifLeeg));
      final o = meet(klif(192000, 19000));
      expect(o.band, Bandbreedte.afgekapt);
      expect(o.isNep, isTrue);
      expect(o.klif, isNotNull);
    });

    test('ook met ruis erboven op het gemiddelde: de mediaan ziet de klif (The Weeknd "Rockin\'", Rihanna)', () {
      final gespetterd = spectrum(192000, (f) => f < 18000 ? -20 : -55);
      final o = meet(gespetterd, mediaan: klif(192000, 18000));
      expect(o.band, Bandbreedte.afgekapt);
      expect(o.afkapHz, inInclusiveRange(17500, 18300));
    });

    test('een opnamefilter valt geleidelijk af (Dire Straits, 44,1 kHz digitaal uit 1985): geen klif', () {
      final geleidelijk = spectrum(176400, (f) => f < 19500 ? -20 : (f < 23500 ? -20 - (f - 19500) / 50 : -100));
      final s = Spectrumstaat(sampleRate: 176400, bandHz: 50, gemiddeld: geleidelijk, p95: geleidelijk, luid: 400);
      expect(lossyKlif(s, s.db(500, 5000)!), isNull, reason: '20 dB per kHz');
      expect(meet(geleidelijk, sr: 176400).klif, isNull);
    });

    test('een klif met inhoud erboven is geen encoder; boven 21 kHz is het de rand van een 48 kHz-master', () {
      final metInhoud = spectrum(192000, (f) => f < 19000 ? -20 : (f < 19800 ? -100 : -40));
      final s1 = Spectrumstaat(sampleRate: 192000, bandHz: 50, gemiddeld: metInhoud, p95: metInhoud, luid: 400);
      expect(lossyKlif(s1, s1.db(500, 5000)!), isNull);
      // Een diepe klif, maar erboven nog 60 dB onder de muziek: ook dan geen lossy-bewijs (de grens is -75).
      final ruisErboven = spectrum(192000, (f) => f < 19000 ? -20 : -80);
      final s3 = Spectrumstaat(sampleRate: 192000, bandHz: 50, gemiddeld: ruisErboven, p95: ruisErboven, luid: 400);
      expect(lossyKlif(s3, s3.db(500, 5000)!), isNull);
      final hoog = klif(96000, 22000);
      final s2 = Spectrumstaat(sampleRate: 96000, bandHz: 50, gemiddeld: hoog, p95: hoog, luid: 400);
      expect(lossyKlif(s2, s2.db(500, 5000)!), isNull, reason: 'Madonna "Hung Up": opgeschaald, geen encoder');
    });

    test('bij een cd of 24/48 bewaard, maar geen bewijs: daar kan een masterfilter zitten', () {
      final o = meet(klif(48000, 20000), sr: 48000);
      expect(o.klif, isNotNull);
      expect(o.band, isNot(Bandbreedte.afgekapt));
      expect(o.isNep, isFalse);
    });
  });

  group('b. de bovenband ook op de mediaan', () {
    test('Madonna "Hung Up": -55 dB op het gemiddelde (afgekapte pieken), digitale stilte op de mediaan → opgeschaald', () {
      final gem = spectrum(96000, (f) => f < 22500 ? -20 : -75);
      final med = spectrum(96000, (f) => f < 22500 ? -20 : -140);
      final o = meet(gem, mediaan: med, sr: 96000);
      expect(o.ultraDb, greaterThan(volOpgeschaaldStil), reason: 'het gemiddelde alleen zag inhoud');
      expect(o.ultraMed, lessThanOrEqualTo(volOpgeschaaldStil));
      expect(o.boven, Bovenband.leeg);
      expect(o.isNep, isTrue);
    });

    test('echte hi-res: inhoud boven 24,5 kHz in allebei, geen rand', () {
      final o = meet(echt(96000), sr: 96000);
      expect(o.boven, Bovenband.vol);
      expect(o.ultraMed, greaterThan(echteHiresUltra));
      expect(o.randDb, lessThan(volOpgeschaaldWand));
      expect(o.streng, isTrue);
    });

    test('bij 44,1 of 48 kHz geen bovenband: niets bewaard', () {
      final o = meet(echt(48000), sr: 48000);
      expect(o.ultraMed, isNull);
      expect(o.randDb, isNull);
    });
  });

  group('de 8 houden: echte hi-res volgens de meting', () {
    test('gladde inhoud tot ver boven 24,5 kHz, geen rand, geen klif: echt', () {
      expect(meet(echt(96000), sr: 96000).echteHiresInhoud, isTrue);
      expect(meet(echt(192000)).echteHiresInhoud, isTrue);
    });

    test('een cd-rand op 21 kHz met ruis erboven (Dire Straits, Liberian Girl): niet "echt", wel geen nep', () {
      final rand = spectrum(96000, (f) => f < 21000 ? -20 : -50);
      final o = meet(rand, sr: 96000);
      expect(o.randDb, greaterThanOrEqualTo(volOpgeschaaldWand));
      expect(o.echteHiresInhoud, isFalse);
      expect(o.isNep, isFalse);
    });

    test('net te weinig erboven (-80 dB), zonder rand of muur: niet "echt" — de grens is -75', () {
      // Vanaf 17 kHz 11 dB per kHz zachter tot -100: nergens een muur of rand, en boven 24,5 kHz 80 dB onder de muziek.
      final daalt = spectrum(96000, (f) => f < 17000 ? -20 : (-20 - (f - 17000) * 11 / 1000).clamp(-100.0, -20.0));
      final o = meet(daalt, sr: 96000);
      expect(o.boven, Bovenband.vol);
      expect(o.band, Bandbreedte.doorlopend);
      expect(o.randDb, lessThan(volOpgeschaaldWand));
      expect(o.ultraMed, inInclusiveRange(-90, echteHiresUltra));
      expect(o.echteHiresInhoud, isFalse);
    });

    test('elke tegenspraak telt: leeg op het gemiddelde, een muur op het gemiddelde, opgeblazen bits, kapot', () {
      final leegGem = meet(spectrum(96000, (f) => f < 20000 ? -20 : -140), mediaan: echt(96000), sr: 96000);
      expect(leegGem.boven, Bovenband.leeg);
      expect(leegGem.echteHiresInhoud, isFalse);
      final muurGem = meet(spectrum(96000, (f) => f < 20000 ? -20 : -70), mediaan: echt(96000), sr: 96000);
      expect(muurGem.band, Bandbreedte.vermoedelijk);
      expect(muurGem.boven, Bovenband.vol);
      expect(muurGem.echteHiresInhoud, isFalse);
      final s = Spectrumstaat(sampleRate: 96000, bandHz: 50, gemiddeld: echt(96000), p95: echt(96000), luid: 400, mediaan: echt(96000));
      final opgeblazen = oordeelVol(s: s, kopSampleRate: 96000, kopBits: 24, gebruikteBits: 16, nietNulSamples: 5000000);
      expect(opgeblazen.echteHiresInhoud, isFalse);
      final kapot = oordeelVol(
          s: s, kopSampleRate: 96000, kopBits: 24, gebruikteBits: 24, nietNulSamples: 5000000, integriteit: Integriteit.fout);
      expect(kapot.echteHiresInhoud, isFalse);
      final gezond = oordeelVol(
          s: s, kopSampleRate: 96000, kopBits: 24, gebruikteBits: 24, nietNulSamples: 5000000, integriteit: Integriteit.klopt);
      expect(gezond.echteHiresInhoud, isTrue);
    });

    test('te weinig erboven, nep, of nog niet streng gemeten: niet "echt"', () {
      final zacht = spectrum(96000, (f) => f < 20000 ? -20 : -100);
      expect(meet(zacht, sr: 96000).echteHiresInhoud, isFalse);
      expect(meet(klif(192000, 19000)).echteHiresInhoud, isFalse);
      final oud = Echtheidsoordeel.fromJson(meet(echt(96000), sr: 96000).toJson()..remove('st'))!;
      expect(oud.echteHiresInhoud, isFalse, reason: 'een oud oordeel weet het niet: eerst meten');
      expect(meet(echt(48000), sr: 48000).echteHiresInhoud, isFalse, reason: 'geen bovenband om te meten');
    });
  });

  group('c. een "vinylrip" die geen plaat is', () {
    test('Captain Jack, Blue: een klif op 20 kHz en digitale stilte erboven', () {
      final o = meet(klif(48000, 20000), sr: 48000);
      expect(vinylTegengesproken(o), isTrue);
      expect(vinylKlifZin(o), matches(RegExp(r'^geen plaat: een klif van \d+ dB op (19|20),\d kHz, erboven digitale stilte \(-\d+ dB\) — zo snijdt een mp3$')));
    });

    test('een echte plaat ruist erboven (Cutting Crew, 32/384): geen klif, of te veel erboven', () {
      expect(vinylTegengesproken(meet(echt(96000), sr: 96000)), isFalse);
      final ruis = spectrum(48000, (f) => f < 20000 ? -20 : -60);
      expect(vinylTegengesproken(meet(ruis, sr: 48000)), isFalse);
      const zonder = Echtheidsoordeel(bits: Bitdiepte.spreektNietTegen, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend);
      expect(vinylTegengesproken(zonder), isFalse);
      expect(vinylKlifZin(zonder), 'geen plaat');
    });

    test('een klif met -80 erboven is genoeg voor een hi-res, maar voor een plaat moet het digitaal stil zijn', () {
      const k = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.onbekend,
          band: Bandbreedte.vermoedelijk,
          klif: (hz: 20000, db: 50, na: -80));
      expect(vinylTegengesproken(k), isFalse);
    });
  });

  group('bewaren en opnieuw meten', () {
    test('de nieuwe velden reizen mee; een oud oordeel mist ze en wordt opnieuw gemeten', () {
      final o = meet(klif(192000, 19000));
      final terug = Echtheidsoordeel.fromJson(o.toJson())!;
      expect(terug.klif?.hz, o.klif?.hz);
      expect(terug.klif?.na, o.klif?.na);
      expect(terug.ultraMed, o.ultraMed);
      expect(terug.randDb, o.randDb);
      expect(terug.streng, isTrue);
      expect(terug.mistStreng, isFalse);
      final b = o.bewezenDoor('x');
      expect((b.klif, b.ultraMed, b.randDb, b.streng), (o.klif, o.ultraMed, o.randDb, o.streng));
      final oud = Echtheidsoordeel.fromJson(o.toJson()..remove('st')..remove('kl')..remove('um')..remove('rd'))!;
      expect((oud.streng, oud.klif, oud.ultraMed, oud.randDb), (false, null, null, null));
      expect(oud.mistStreng, isTrue);
    });

    test('het bewijs van een andere kopie gaat niet verloren door opnieuw te meten (41 oordelen droegen er een)', () {
      const oud = Echtheidsoordeel(
          bits: Bitdiepte.onbekend,
          boven: Bovenband.onbekend,
          band: Bandbreedte.afgekapt,
          afkapHz: 20350,
          bewijs: 'je cd loopt door tot 20,95 kHz');
      const nieuw = Echtheidsoordeel(
          bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.vermoedelijk, afkapHz: 20500, streng: true);
      final b = behoudBewijs(nieuw, oud);
      expect(b.bewijs, 'je cd loopt door tot 20,95 kHz');
      expect(b.band, Bandbreedte.afgekapt);
      expect(b.streng, isTrue);
      const elders = Echtheidsoordeel(
          bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.vermoedelijk, afkapHz: 19500, streng: true);
      expect(behoudBewijs(elders, oud).bewijs, isNull, reason: 'een andere muur: een ander bestand');
      expect(identical(behoudBewijs(nieuw, null), nieuw), isTrue);
      const al = Echtheidsoordeel(bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.afgekapt, afkapHz: 20400);
      expect(identical(behoudBewijs(al, oud), al), isTrue, reason: 'al bewezen door de meting zelf');
    });
  });

  group('f. welke bestanden de veger meet', () {
    Track t(String ext, {int bits = 24}) =>
        Track(path: 'D:/m/a.$ext', title: 'a', artist: 'b', album: 'c', isFlac: ext == 'flac', sampleRate: 96000, bitsPerSample: bits);
    test('FLAC, en sinds 01-12-2026 ook WavPack, APE, AIFF en WAV; geen DSD, geen m4a, geen mp3', () {
      expect(EchtheidVeger.meetbaar(t('flac')), isTrue);
      expect(EchtheidVeger.meetbaar(t('wv')), isTrue, reason: 'Michael Jackson "Earth Song" (WavPack) was nooit gemeten');
      expect(EchtheidVeger.meetbaar(t('ape')), isTrue);
      expect(EchtheidVeger.meetbaar(t('aiff', bits: 16)), isTrue);
      expect(EchtheidVeger.meetbaar(t('wav', bits: 16)), isTrue);
      expect(EchtheidVeger.meetbaar(t('dsf', bits: 1)), isFalse);
      expect(EchtheidVeger.meetbaar(t('m4a', bits: 16)), isFalse);
      expect(EchtheidVeger.meetbaar(t('mp3', bits: 0)), isFalse);
    });
  });

  group('aangesloten', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

    test('de nakijker houdt echte hi-res, en wacht op de meting', () {
      final m = bron('lib/main.dart');
      expect(m, contains('          if (o != null && o.echteHiresInhoud) {\n'));
      expect(m, contains('            return true;\n          }\n'));
      expect(m, contains('          if ((versie?.sampleRate ?? 0) > 48000 && !(o?.streng ?? false)) return false;\n'));
    });

    test('bij binnenkomst, in Kiezen en bij de soortvraag: geen nep-vinyl', () {
      final o = bron('lib/online.dart');
      expect(o, contains('    if (plan.soort == Kopiesoort.vinyl && oordeel != null && vinylTegengesproken(oordeel)) {\n'));
      expect(o, contains('    if (soort == Kopiesoort.vinyl && oordeel != null && vinylTegengesproken(oordeel)) return weg(vinylKlifZin(oordeel));\n'));
      expect(o, contains('      if (gemeten(staged.path) case final o? when vinylTegengesproken(o)) {\n'));
    });

    test('de veger meet alles wat meetbaar is, en houdt het bewijs', () {
      final v = bron('lib/echtheid_veger.dart');
      expect(v, contains('          if (meetbaar(t) &&\n'));
      expect(v, contains('        final o = gemetenNu == null ? null : behoudBewijs(gemetenNu, oud);\n'));
    });
  });

  // Op echte audio, met echte ffmpeg: een mp3-klif op 18 kHz in een 24/96, en een "vinyl" 24/48 met een klif op 20 kHz.
  group('op echte audio', () {
    final ffmpeg = Ffmpeg().pad;
    late Directory map;
    setUpAll(() => map = Directory.systemTemp.createTempSync('strenge_meting_'));
    tearDownAll(() {
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<File> maak(String naam, {required int sr, double? klifHz}) async {
      final f = File('${map.path}${Platform.pathSeparator}$naam.flac');
      final r = await Process.run(ffmpeg!, [
        '-v', 'error', '-y', //
        '-f', 'lavfi', '-i', 'anoisesrc=color=pink:sample_rate=$sr:duration=30:amplitude=0.25:seed=7',
        '-ac', '2',
        if (klifHz != null) ...['-af', "firequalizer=gain='if(lt(f,$klifHz),0,-150)':delay=0.05:accuracy=10"],
        '-c:a', 'flac', '-sample_fmt', 's32', '-bits_per_raw_sample', '24',
        f.path,
      ]);
      if (r.exitCode != 0) throw StateError('ffmpeg maakte $naam niet: ${r.stderr}');
      return f;
    }

    Future<Echtheidsoordeel> meetEcht(File f, int sr) async =>
        (await meetHeelBestand(exe: ffmpeg!, pad: f.path, kopSampleRate: sr, kopBits: 24, duurSeconden: 30))!;

    test('een mp3-klif op 18 kHz in een 24/96: afgekapt, met de klif bewaard', () async {
      final o = await meetEcht(await maak('klif96', sr: 96000, klifHz: 18000), 96000);
      expect(o.streng, isTrue);
      expect(o.klif, isNotNull, reason: 'band ${o.band}, ${o.afkapHz} Hz');
      expect(o.band, Bandbreedte.afgekapt);
      expect(o.echteHiresInhoud, isFalse);
    }, skip: ffmpeg == null ? 'geen ffmpeg' : false);

    test('een "vinyl" 24/48 met een klif op 20 kHz: geen plaat', () async {
      final o = await meetEcht(await maak('vinyl48', sr: 48000, klifHz: 20000), 48000);
      expect(o.klif, isNotNull);
      expect(vinylTegengesproken(o), isTrue);
    }, skip: ffmpeg == null ? 'geen ffmpeg' : false);

    test('ruis tot 48 kHz zonder klif: echte hi-res', () async {
      final o = await meetEcht(await maak('echt96', sr: 96000), 96000);
      expect(o.klif, isNull);
      expect(o.echteHiresInhoud, isTrue, reason: 'um ${o.ultraMed}, rd ${o.randDb}, band ${o.band}, boven ${o.boven}');
    }, skip: ffmpeg == null ? 'geen ffmpeg' : false);
  });
}
