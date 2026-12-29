/// De keuring: alleen wat bewezen beter is komt erin, en wat kapot is nooit.
///
/// Elk geval hieronder is op 29-09-2026 aan Sabers eigen bibliotheek gemeten, na zijn melding bij Blood
/// On The Dance Floor: *"als er een slechtere binnenkomt dan wat ik heb moet die weg, en moet mijn
/// betere kwaliteit die ik al had blijven."* Van de 95 bestanden in `_dubbel` hadden er 47 een opvolger
/// met lagere getallen op de badge; een deel terecht, het grootste deel niet.
///
/// De foutregels van ffmpeg zijn letterlijk overgenomen van de bestanden die op 14-09-2026 bij het
/// volledig decoderen van alle 1404 bestanden als kapot — of als vals alarm — uit de bus kwamen.
library;

import 'dart:io';

import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/ffmpeg.dart';
import 'package:debridmusic/integriteit.dart';
import 'package:debridmusic/keuring.dart';
import 'package:debridmusic/nultoets.dart';
import 'package:debridmusic/nultoets_meter.dart' show nulSleutel;
import 'package:debridmusic/online.dart';
import 'package:debridmusic/organize.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/vaste_keuze.dart';
import 'package:flutter_test/flutter_test.dart';

const _leeg = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen, boven: Bovenband.leeg, band: Bandbreedte.doorlopend);
const _vol = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend);
const _muur = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen, boven: Bovenband.onbekend, band: Bandbreedte.afgekapt, afkapHz: 16900);
const _schoon = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend);

Kwaliteit _flac(int rate, [Echtheidsoordeel? o]) =>
    kwaliteitUit(verliesvrij: true, kopRate: rate, formaat: 4, oordeel: o);

void main() {
  group('Blood On The Dance Floor, zoals het op 29-09-2026 lag', () {
    test('DE KERN: Is It Scary — een ONGEMETEN 24/48 duwt een opgeschaalde 24/96 niet weg', () {
      // Oud: 24/96, boven 22 kHz leeg (opgeschaald). Nieuw: 24/48, niets te bewijzen boven de cd, en niet gemeten.
      expect(vergelijkKwaliteit(_flac(48000), _flac(96000, _leeg)), 0,
          reason: 'gelijk — en dan blijft wat er stond');
    });

    test('Stranger In Moscow — een GEMETEN schone 24/44,1 wint sinds 28-10-2026 van een opgeschaalde 24/96', () {
      // Saber, 28-10-2026: "Ik wil geen fake enkel echt … liever cd kwaliteit dan fake studio!" Tot dan was dit gelijk.
      expect(vergelijkKwaliteit(_flac(44100, _schoon), _flac(96000, _leeg)), greaterThan(0));
    });

    test('Earth Song — een ongemeten WavPack 24/96 bewijst niets tegen een FLAC', () {
      final wv = kwaliteitUit(verliesvrij: true, kopRate: 96000, formaat: 4);
      expect(wv.klasse, Klasse.onbewezenHires);
      expect(vergelijkKwaliteit(wv, _flac(96000, _leeg)), 0);
      expect(vergelijkKwaliteit(_flac(96000, _leeg), wv), 0, reason: 'en andersom evenmin');
    });
  });

  group('de terechte vervangingen blijven terecht', () {
    test('Material Girl — een GEMETEN echte 24/96 wint van een opgeschaalde 24/192', () {
      expect(vergelijkKwaliteit(_flac(96000, _vol), _flac(192000, _leeg)), greaterThan(0));
    });

    test('7 Years — een echte cd wint van een 24/48 die uit een mp3 kwam', () {
      expect(vergelijkKwaliteit(_flac(44100, _schoon), _flac(48000, _muur)), greaterThan(0));
    });

    test('tussen twee bewezen hi-res wint de hoogste bewezen bemonstering', () {
      expect(vergelijkKwaliteit(_flac(192000, _vol), _flac(96000, _vol)), greaterThan(0));
    });

    test('een verliesvrij bestand wint van een mp3, ook ongemeten', () {
      final mp3 = kwaliteitUit(verliesvrij: false, kopRate: 44100, formaat: 1);
      expect(vergelijkKwaliteit(_flac(44100), mp3), greaterThan(0));
      expect(vergelijkKwaliteit(kwaliteitUit(verliesvrij: true, kopRate: 96000, formaat: 4), mp3),
          greaterThan(0), reason: 'een ongemeten hi-res-claim is wél beter dan lossy');
    });
  });

  group('wat kapot is, verliest altijd', () {
    test('een heel mp3 wint van een kapotte FLAC', () {
      final kapot = kwaliteitUit(verliesvrij: true, kopRate: 96000, formaat: 4, oordeel: _vol, kapot: true);
      final mp3 = kwaliteitUit(verliesvrij: false, kopRate: 44100, formaat: 1);
      expect(kapot.klasse, Klasse.kapot);
      expect(vergelijkKwaliteit(mp3, kapot), greaterThan(0));
    });
  });

  group('24 bit boven 16 bit, maar alleen bewezen diep (23-10-2026, Ellie Goulding — Close To Me)', () {
    // Letterlijk de oordelen uit echtheid_oordelen.json van 23-10-2026, 06:04: de 16-bitkopie die bleef staan
    // en de 24-bitkopie van TIDAL die opzij ging.
    const zestien = Echtheidsoordeel(
        bits: Bitdiepte.onbekend,
        boven: Bovenband.onbekend,
        band: Bandbreedte.doorlopend,
        gebruikteBits: 16,
        afkapHz: 21100,
        integriteit: Integriteit.klopt);
    const vierentwintig = Echtheidsoordeel(
        bits: Bitdiepte.spreektNietTegen,
        boven: Bovenband.onbekend,
        band: Bandbreedte.doorlopend,
        gebruikteBits: 24,
        afkapHz: 21100,
        integriteit: Integriteit.klopt);

    test('DE KERN: de gemeten 24/44,1 wint van de 16/44,1', () {
      expect(_flac(44100, vierentwintig).diep, isTrue);
      expect(_flac(44100, zestien).diep, isFalse);
      expect(vergelijkKwaliteit(_flac(44100, vierentwintig), _flac(44100, zestien)), greaterThan(0));
      expect(vergelijkKwaliteit(_flac(44100, zestien), _flac(44100, vierentwintig)), lessThan(0));
    });

    test('opgeblazen 16 bit in een 24-bitkop is niet diep', () {
      const opgeblazen = Echtheidsoordeel(
          bits: Bitdiepte.opgeblazen, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16);
      expect(_flac(44100, opgeblazen).diep, isFalse);
      // En sinds 28-10-2026 verliest hij van de eerlijke 16 bit: zijn kop liegt (nep_studio_test.dart).
      expect(vergelijkKwaliteit(_flac(44100, opgeblazen), _flac(44100, zestien)), lessThan(0));
    });

    test('een opgeschaalde cd vult ook alle bits — en wint dus niet', () {
      const opgeschaald = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.leeg, band: Bandbreedte.doorlopend, gebruikteBits: 24);
      expect(_flac(96000, opgeschaald).diep, isFalse);
      // En sinds 28-10-2026 verliest hij van de eerlijke cd (nep_studio_test.dart).
      expect(vergelijkKwaliteit(_flac(96000, opgeschaald), _flac(44100, zestien)), lessThan(0));
    });

    test('een vermoedelijke mp3-muur met 24 bits in gebruik wint niet', () {
      // Een mp3 die tot 24 bit gedecodeerd is gebruikt ze allemaal; LAME 320 kapt op 20 kHz af.
      const mp3Muur = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.onbekend,
          band: Bandbreedte.vermoedelijk,
          afkapHz: 20000,
          gebruikteBits: 24);
      expect(_flac(44100, mp3Muur).diep, isFalse);
      // Tot 04-12-2026 gelijk; sinds "enkel echt" verliest een kop die meer belooft dan bewezen is van je schone cd.
      expect(vergelijkKwaliteit(_flac(44100, mp3Muur), _flac(44100, zestien)), lessThan(0));
    });

    test('zonder doorlopend spectrum geen bewijs: band onbekend telt niet', () {
      const stil = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.onbekend, band: Bandbreedte.onbekend, gebruikteBits: 24);
      expect(_flac(44100, stil).diep, isFalse);
    });

    test('de bits beslissen niet over de klasse heen: een afgekapte 24 bit verliest nog steeds', () {
      const afgekapt = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.onbekend,
          band: Bandbreedte.afgekapt,
          afkapHz: 16000,
          gebruikteBits: 24);
      expect(vergelijkKwaliteit(_flac(44100, afgekapt), _flac(44100, zestien)), lessThan(0));
    });

    test('bewezen hires: eerst de bemonstering, dan pas de bits', () {
      const vol24 = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 24);
      expect(vergelijkKwaliteit(_flac(192000, _vol), _flac(96000, vol24)), greaterThan(0));
      expect(vergelijkKwaliteit(_flac(96000, vol24), _flac(96000, _vol)), greaterThan(0));
    });

    test('ook als beide jouw keuze zijn — wat TIDAL ophaalt is altijd jouw keuze; sinds 27-10 met de nultoets', () {
      final map = Directory.systemTemp.createTempSync('dm_diep_');
      addTearDown(() => map.deleteSync(recursive: true));
      final oud = File('${map.path}${Platform.pathSeparator}Close To Me.flac')..writeAsBytesSync(List.filled(64, 0));
      final nieuw = File('${map.path}${Platform.pathSeparator}Close To Me (2).flac')
        ..writeAsBytesSync(List.filled(64, 1));
      Voorkennis kennis(Nuluitkomst? nul) => (
            vast: {sleutelVoor(oud.path), sleutelVoor(nieuw.path)},
            oordelen: {echtheidSleutelVoor(oud.path): zestien, echtheidSleutelVoor(nieuw.path): vierentwintig},
            kapot: <String>{},
            nul: {if (nul != null) nulSleutel(nieuw.path, oud.path): nul},
          );
      // Je 16 bit is de 24 bit, afgerond (Ellie Goulding — Close To Me, TIDAL HIRES tegen LOSSLESS: rest −97,7 dBFS).
      expect(firstIsBetter(nieuw, oud, kennis: kennis(Nuluitkomst.bron)), isTrue);
      expect(firstIsBetter(oud, nieuw, kennis: kennis(Nuluitkomst.bron)), isFalse);
      // Niet gemeten: de bits bewijzen niets — beide jouw keuze, dus blijft wat er stond.
      expect(firstIsBetter(nieuw, oud, kennis: kennis(null)), isFalse);
      expect(firstIsBetter(oud, nieuw, kennis: kennis(null)), isFalse);
      // Een andere master in 24 bit zonder officiële bron: niet bewezen meer dan je cd, en je cd blijft (04-12-2026,
      // "enkel echt": "CD blijft wel staan") — ook tegen je eigen keuze.
      expect(firstIsBetter(oud, nieuw, kennis: kennis(Nuluitkomst.anders)), isTrue);
      expect(firstIsBetter(nieuw, oud, kennis: kennis(Nuluitkomst.anders)), isFalse);
      // Je cd, verzet (D'Eux 01), of een gedecodeerde stream (Destin): de cd wint.
      for (final nul in [Nuluitkomst.bewerkt, Nuluitkomst.lossy]) {
        expect(firstIsBetter(oud, nieuw, kennis: kennis(nul)), isTrue, reason: '$nul');
        expect(firstIsBetter(nieuw, oud, kennis: kennis(nul)), isFalse, reason: '$nul');
      }
    });

    test('metNultoets: alleen een bron houdt zijn diepte', () {
      final diep = _flac(44100, vierentwintig), plat = _flac(44100, zestien);
      expect(metNultoets(diep, plat, Nuluitkomst.bron).diep, isTrue);
      expect(vergelijkKwaliteit(metNultoets(diep, plat, Nuluitkomst.bron), plat), greaterThan(0));
      expect(vergelijkKwaliteit(metNultoets(diep, plat, null), plat), 0, reason: 'niet gemeten bewijst niets');
      // Een andere master: niet bewezen meer dan je cd ([Kwaliteit.onbewezen], 04-12-2026).
      expect(vergelijkKwaliteit(metNultoets(diep, plat, Nuluitkomst.anders), plat), lessThan(0));
      expect(vergelijkKwaliteit(metNultoets(diep, plat, Nuluitkomst.bewerkt), plat), lessThan(0));
      expect(metNultoets(diep, plat, Nuluitkomst.lossy).klasse, Klasse.uitLossy);
      // Waar de diepte niet beslist, verandert er niets — ook niet bij een "bewerkt".
      expect(metNultoets(plat, diep, Nuluitkomst.bewerkt), plat);
      expect(metNultoets(diep, diep, Nuluitkomst.bewerkt), diep);
    });
  });

  group('het formaat telt alleen bij gelijke klasse, en alleen als het een echt verschil is', () {
    test('FLAC boven WAV — een WAV kan deze app niet taggen', () {
      final wav = kwaliteitUit(verliesvrij: true, kopRate: 44100, formaat: 3);
      expect(vergelijkKwaliteit(_flac(44100), wav), greaterThan(0));
    });

    test('WavPack en FLAC zijn gelijk: geen van beide duwt de ander weg', () {
      final wv = kwaliteitUit(verliesvrij: true, kopRate: 44100, formaat: 4);
      expect(vergelijkKwaliteit(wv, _flac(44100)), 0);
    });
  });

  group('heel of kapot — de decodeerproef', () {
    // Letterlijk wat ffmpeg die dag zei (het adres na de @ weggelaten).
    const sonOfAGun = [
      '[flac @ X] [error] invalid sync code',
      '[flac @ X] [error] invalid frame header',
      '[flac @ X] [error] decode_frame() failed',
      '[aist#0:0/flac @ X] [dec:flac @ X] [error] Decoding error: Invalid data found when processing input',
    ];

    test('DE VAL: Son Of A Gun — een ID3-tag achteraan is geen schade', () {
      // Vier foutregels, en toch heel: de decodering haalt de volle 356,3 s. Op 14-09-2026 gaf dit soort
      // gemopper 25 valse alarmen op 1404 bestanden.
      final h = beoordeelDecode(exitCode: 0, foutregels: sonOfAGun, kopSeconden: 356.3, gedecodeerdSeconden: 356.3);
      expect(h.heel, isTrue);
    });

    test('DE KERN: Just Dance — afgekapt, en dat zie je alleen door te decoderen', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: const [
        '[flac @ X] [error] invalid residual',
        '[flac @ X] [error] decode_frame() failed',
        '[aist#0:0/flac @ X] [dec:flac @ X] [error] Decoding error: Invalid data found when processing input',
      ], kopSeconden: 242.8, gedecodeerdSeconden: 192.9);
      expect(h.heel, isFalse);
      expect(h.reden, contains('192.9'));
    });

    test('Sommeil — speelt 0,1 van 218,7 s, ook zonder één foutregel', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: const [], kopSeconden: 218.7, gedecodeerdSeconden: 0.1);
      expect(h.heel, isFalse);
    });

    test('Give Me Some Love — volle lengte, maar 22 stukken niet te decoderen: rot in het midden', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: [
        for (var i = 0; i < 22; i++)
          '[aist#0:0/flac @ X] [dec:flac @ X] [error] Decoding error: Invalid data found when processing input',
        for (var i = 0; i < 15; i++) '[flac @ X] [error] decode_frame() failed',
      ], kopSeconden: 217.0, gedecodeerdSeconden: 217.0);
      expect(h.heel, isFalse);
    });

    test('schade IN een frame is kapot, ook bij één enkele regel', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: const ['[flac @ X] [error] invalid residual'],
          kopSeconden: 200, gedecodeerdSeconden: 200);
      expect(h.heel, isFalse);
    });

    test('Perfect — niet eens te openen', () {
      final h = beoordeelDecode(exitCode: 1, foutregels: const [
        '[in#0 @ X] [error] Error opening input: Invalid data found when processing input',
      ]);
      expect(h.heel, isFalse);
      expect(h.reden, 'niet te openen');
    });

    test('DE GRENS: een laatste frame dat een fractie korter uitvalt is geen afkap', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: const [], kopSeconden: 336.17, gedecodeerdSeconden: 336.1);
      expect(h.heel, isTrue);
    });

    test('zonder bekende koplengte (een mp3) telt de lengte niet', () {
      final h = beoordeelDecode(exitCode: 0, foutregels: const [], gedecodeerdSeconden: 12);
      expect(h.heel, isTrue);
    });
  });

  group('op schijf, met ffmpeg', () {
    late Directory map;
    final ffmpeg = Ffmpeg().pad;
    // **Aan het eind alles nog eens wissen, tot het weg blijft.** De decodeerproef bewaart zijn uitslagen
    // zonder erop te wachten (`integriteit.json`), en die late schrijfbeurt houdt de map open of zet hem
    // terug: gemeten op 29-09-2026 bleven er zo 170 mappen in %TEMP% achter na een dag toetsen. Niet per
    // toets wachten — dat verschoof ooit de timing van een poorttoets —, maar één keer aan het eind.
    final teWissen = <Directory>[];
    tearDownAll(() async {
      for (var ronde = 0; ronde < 30 && teWissen.any((d) => d.existsSync()); ronde++) {
        for (final d in teWissen) {
          try {
            if (d.existsSync()) d.deleteSync(recursive: true);
          } catch (_) {/* nog in gebruik; volgende ronde */}
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    setUp(() {
      map = Directory.systemTemp.createTempSync('dm_keuring_');
      teWissen.add(map);
      setAppDirForTest(map.path);
      resetIntegriteitVoorTest();
    });
    tearDown(() {
      resetIntegriteitVoorTest();
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<File> maakFlac(String naam, int seconden) async {
      final f = File('${map.path}${Platform.pathSeparator}$naam');
      final r = await Process.run(ffmpeg!, [
        '-nostdin', '-v', 'error', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=$seconden:sample_rate=44100',
        '-c:a', 'flac', f.path,
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return f;
    }

    test('DE KERN: een afgekapte FLAC wordt herkend, een hele niet', () async {
      final heel = await maakFlac('heel.flac', 20);
      final afgekapt = await maakFlac('afgekapt.flac', 20);
      final bytes = afgekapt.readAsBytesSync();
      afgekapt.writeAsBytesSync(bytes.sublist(0, bytes.length * 4 ~/ 10));

      expect((await controleerHeel(heel.path))!.heel, isTrue);
      final k = await controleerHeel(afgekapt.path);
      expect(k!.heel, isFalse, reason: 'de kop belooft 20 s, er staat 8');
      expect(bekendKapot(afgekapt.path), isTrue);
      expect(bekendKapot(heel.path), isFalse);
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);

    /// Snap!, "Rhythm Is a Dancer", 24-12-2026: van Soulseek, voor de kerstlijst. Achter de gegevens stond nog 3,3 MB van een
    /// oude hoes vóór het eerste geluid. ffmpeg vond er geen geluid in, gaf code 0 en geen enkele foutregel — en dat heette
    /// heel. Het bestand bleef vijf dagen als stil nummer in de bibliotheek.
    test('een bestand waar geen geluid uit komt, is niet heel — ook als ffmpeg geen fout noemt', () async {
      final f = await maakFlac('stil.flac', 20);
      final b = f.readAsBytesSync();
      var p = 4;
      while (true) {
        final laatste = b[p] & 0x80 != 0;
        p += 4 + ((b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3]);
        if (laatste) break;
      }
      f.writeAsBytesSync([...b.sublist(0, p), ...List.filled(3328542, 0x55), ...b.sublist(p)]);
      final k = await controleerHeel(f.path);
      expect(k!.heel, isFalse);
      expect(k.reden, contains('geen geluid'));
      expect(bekendKapot(f.path), isTrue);
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);

    test('de uitslag verhuist mee met het bestand', () async {
      final a = await maakFlac('a.flac', 5);
      final bytes = a.readAsBytesSync();
      a.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 3));
      await controleerHeel(a.path);
      final b = await a.rename('${map.path}${Platform.pathSeparator}b.flac');
      herNoemIntegriteit(a.path, b.path);
      expect(bekendKapot(b.path), isTrue);
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);

    test('DE KERN: een kapotte Soulseek-overdracht wordt een mislukte poging', () async {
      // Dit is de doorgang waar élke Soulseek-download langskomt (`_cleanStaging`). Een mislukte
      // poging laat de race de volgende peer proberen, en het kapotte bestand ruimt diezelfde doorgang op.
      final f = await maakFlac('binnen.flac', 10);
      final bytes = f.readAsBytesSync();
      f.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      final regels = <String>[];
      final uit = await DownloadManager.keurOverdracht(SlskDone(f.path), spoor: regels.add);
      expect(uit, isA<SlskFail>());
      expect((uit as SlskFail).reason, contains('kapot'));
      expect(regels.single, contains('kapot binnengekomen'));

      final heel = await maakFlac('heel.flac', 10);
      expect(await DownloadManager.keurOverdracht(SlskDone(heel.path)), isA<SlskDone>());
      final mislukt = SlskFail('peer offline');
      expect(await DownloadManager.keurOverdracht(mislukt), same(mislukt), reason: 'wat al mislukte, blijft zo');
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);

    test('DE KERN: wat al in je bibliotheek stond wordt nooit gewist, alleen opzij gezet', () async {
      // Op de gewone Soulseek-weg gaf de plaatsing geen parkeermap mee als de bibliotheek het nummer niet
      // herkende maar er wél een bestand op de doelplek lag — en dan werd dát gewist.
      final root = Directory('${map.path}${Platform.pathSeparator}muziek')..createSync();
      const tags = TrackTags(
          title: 'Is It Scary', artist: 'Michael Jackson', album: 'Blood On The Dance Floor', trackNo: 5, trackTotal: 13);
      final doel = File('${root.path}${Platform.pathSeparator}${relativePathFor(tags, ext: '.flac')}');
      doel.parent.createSync(recursive: true);
      final oud = await maakFlac('oud.flac', 10);
      final bytes = oud.readAsBytesSync();
      doel.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2)); // kapot: dan wint de nieuwe
      await controleerHeel(doel.path);
      final nieuw = await maakFlac('nieuw.flac', 10);
      await controleerHeel(nieuw.path);

      final uit = await placeFileDetailed(nieuw, root.path, tags: tags);
      expect(uit.how, Placement.moved);
      final dubbel = Directory('${root.path}${Platform.pathSeparator}$parkeerMap');
      expect(dubbel.existsSync(), isTrue, reason: 'de oude hoort opzij te staan, niet weg');
      expect(dubbel.listSync().whereType<File>(), hasLength(1));
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);

    test('DE KERN: een kapotte kopie van jou verliest van een hele binnenkomer', () async {
      final kapot = await maakFlac('oud.flac', 10);
      final bytes = kapot.readAsBytesSync();
      kapot.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      final nieuw = await maakFlac('nieuw.flac', 10);
      await controleerHeel(kapot.path);
      await controleerHeel(nieuw.path);
      expect(firstIsBetter(nieuw, kapot), isTrue);
      expect(firstIsBetter(kapot, nieuw), isFalse);
    }, skip: ffmpeg == null ? 'geen ffmpeg op deze machine' : false);
  });
}
