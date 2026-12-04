// "Enkel echt" (Saber, 04-12-2026). Destiny's Child "Emotion" stond als "studio 24/96" in de app en had zijn echte cd
// verdrongen: een mp3 met ruis erbovenop. "Hoe komt het dat de app deze heeft doorgelaten? Dit mag absoluut niet." En:
// "Ja, dit moet voor eens en voor altijd goed gemaakt worden. Ik wil geen nep of fake. Is het fake of nep? CD bijhouden.
// Enkel als het echt is, studio of vinyl bijhouden. Anders niets. CD blijft wel staan." Na de droge telling (426 kopieën
// bij de start naar _dubbel): "Alles onbewezen weg".
//
// Wat deze toets vastlegt:
// * de ruisklif ([ruisKlif]): een lossy klif in de mp3-zone met een vlakke ruisvloer erboven (Emotion, Toni Braxton);
// * de keuring: een kop die meer belooft dan bewezen is ([Kwaliteit.onbewezen]) verliest van je cd;
// * het bewijs per soort ([soortBewijs]) en de officiële winkel in de tags ([officieleBronUitTags]);
// * bij binnenkomst ([versieplanVoor]), bij de opruiming ([eenPerSoort]) en voor de losse nummers
//   ([herkeurLosseSoorten]);
// * Discogs bij vinyl ([vinylVolgensDiscogs]): een zekere nee maakt een vinyl onbewezen, ook met groefruis; weet Discogs
//   het niet, dan beslist het plaatspoor (Saber, dezelfde dag: "Houden tot Discogs beslist").
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/flac_tags.dart' show readFlacTags;
import 'package:debridmusic/keuring.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/nultoets.dart';
import 'package:debridmusic/nultoets_meter.dart';
import 'package:debridmusic/organize.dart';
import 'package:debridmusic/vaste_keuze.dart' show sleutelVoor;
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vinyl.dart' show officieleBronUitTags;
import 'package:flutter_test/flutter_test.dart';

/// Een kleine maar echte FLAC-kop: STREAMINFO met [hz], [bits], [sec] seconden en de MD5 [md5], en de tags [tags].
Uint8List _flac(
    {required int hz, required int bits, int sec = 200, Map<String, String> tags = const {}, required int md5}) {
  final out = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> body, bool laatste) {
    out.add([(laatste ? 0x80 : 0) | type, (body.length >> 16) & 0xFF, (body.length >> 8) & 0xFF, body.length & 0xFF]);
    out.add(body);
  }

  final si = Uint8List(34);
  final totaal = hz * sec;
  si[10] = (hz >> 12) & 0xFF;
  si[11] = (hz >> 4) & 0xFF;
  si[12] = ((hz & 0x0F) << 4) | (1 << 1) | (((bits - 1) >> 4) & 1);
  si[13] = (((bits - 1) & 0x0F) << 4) | ((totaal >> 32) & 0x0F);
  si[14] = (totaal >> 24) & 0xFF;
  si[15] = (totaal >> 16) & 0xFF;
  si[16] = (totaal >> 8) & 0xFF;
  si[17] = totaal & 0xFF;
  si.setRange(18, 34, List.generate(16, (i) => (md5 + i) & 0xFF));
  blok(0, si, false);
  final b = BytesBuilder();
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final ven = utf8.encode('reference libFLAC 1.4.3');
  u32(ven.length);
  b.add(ven);
  u32(tags.length);
  for (final e in tags.entries) {
    final c = utf8.encode('${e.key}=${e.value}');
    u32(c.length);
    b.add(c);
  }
  blok(4, b.toBytes(), false);
  blok(1, List.filled(64, 0), true);
  out.add(List.filled(8192, 0x5A));
  return out.toBytes();
}

Nulpunt _p(int v, double g, double rel, double abs) => (verschuiving: v, versterkingDb: g, restDb: rel, restDbfs: abs);

/// Een spectrum in banden van 50 Hz, [db] per frequentie.
Float64List _spectrum(int sr, double Function(double hz) db) =>
    Float64List.fromList([for (var k = 0; k < (sr / 2 / 50).floor(); k++) db(k * 50.0)]);

Spectrumstaat _staat(Float64List b, int sr, {Float64List? mediaan}) =>
    Spectrumstaat(sampleRate: sr, bandHz: 50, gemiddeld: b, p95: b, luid: 400, mediaan: mediaan);

/// Muziek op -20 dB tot [klif] Hz, daarboven [vloer].
Float64List _klif(int sr, double klif, double vloer) => _spectrum(sr, (hz) => hz <= klif ? -20 : vloer);

Echtheidsoordeel _vol({required int sr, required int bits, required Float64List gemiddeld, Float64List? mediaan}) =>
    oordeelVol(
      s: _staat(gemiddeld, sr, mediaan: mediaan),
      kopSampleRate: sr,
      kopBits: bits,
      gebruikteBits: bits,
      nietNulSamples: 5000000,
      integriteit: Integriteit.klopt,
    );

// Emotion na de strenge meting: iets boven 24,5 kHz, maar geen echte hi-res (-76 dB op de mediaan).
const _emotion = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen,
    boven: Bovenband.vol,
    band: Bandbreedte.doorlopend,
    gebruikteBits: 24,
    streng: true,
    ultraMed: -76,
    randDb: 3);
const _echteHires = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen,
    boven: Bovenband.vol,
    band: Bandbreedte.doorlopend,
    gebruikteBits: 24,
    streng: true,
    ultraMed: -50,
    randDb: 3);
const _oudHires = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen, boven: Bovenband.vol, band: Bandbreedte.doorlopend, gebruikteBits: 24);
const _cd = Echtheidsoordeel(
    bits: Bitdiepte.onbekend, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16, afkapHz: 21100);
const _cdMuur = Echtheidsoordeel(
    bits: Bitdiepte.onbekend,
    boven: Bovenband.onbekend,
    band: Bandbreedte.vermoedelijk,
    gebruikteBits: 16,
    afkapHz: 19800,
    wandDb: 30);
const _vierentwintig = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen,
    boven: Bovenband.onbekend,
    band: Bandbreedte.doorlopend,
    gebruikteBits: 24,
    afkapHz: 21450);
const _muur24 = Echtheidsoordeel(
    bits: Bitdiepte.spreektNietTegen,
    boven: Bovenband.onbekend,
    band: Bandbreedte.vermoedelijk,
    gebruikteBits: 24,
    afkapHz: 20850,
    wandDb: 40);
const _opgeblazen = Echtheidsoordeel(
    bits: Bitdiepte.opgeblazen, boven: Bovenband.onbekend, band: Bandbreedte.doorlopend, gebruikteBits: 16);

Kwaliteit _k(int hz, Echtheidsoordeel? o) => kwaliteitUit(verliesvrij: true, kopRate: hz, formaat: 4, oordeel: o);

void main() {
  group('de ruisklif: een lossy klif met ruis erboven', () {
    test('DE KERN: Emotion — 16,9 kHz, een vlakke vloer 62 dB onder de muziek', () {
      final r = ruisKlif(_staat(_klif(96000, 16900, -82), 96000), -20);
      expect(r, isNotNull);
      expect(r!.hz, inInclusiveRange(16800, 17300));
      expect(r.db, greaterThanOrEqualTo(ruisKlifDb));
      expect(r.na, closeTo(-62, 1));
    });

    test('Toni Braxton: 21 dB op 16,6 kHz, de vloer 40 dB onder de muziek', () {
      final s = _spectrum(44100, (hz) => hz <= 5000 ? -20 : (hz <= 16600 ? -39 : -60));
      final r = ruisKlif(_staat(s, 44100), -20);
      expect(r, isNotNull);
      expect(r!.db, closeTo(21, 1));
      expect(r.na, closeTo(-40, 1));
    });

    test('digitale stilte erboven is geen ruis: dat is de maat van lossyKlif, niet deze', () {
      expect(ruisKlif(_staat(_klif(48000, 16800, -120), 48000), -20), isNull);
      expect(ruisKlifStil, klifLeeg);
    });

    test('een vloer die verder zakt, is een opnamefilter', () {
      final s = _spectrum(96000, (hz) => hz <= 16900 ? -20 : -60 - (hz - 16900) / 100);
      expect(ruisKlif(_staat(s, 96000), -20), isNull);
    });

    test('een te kleine klif, of een vloer te dicht bij de muziek: niets', () {
      final klein = _spectrum(44100, (hz) => hz <= 5000 ? -20 : (hz <= 16600 ? -45 : -60));
      expect(ruisKlif(_staat(klein, 44100), -20), isNull, reason: '15 dB');
      expect(ruisKlif(_staat(_klif(44100, 16600, -50), 44100), -20), isNull, reason: 'de vloer 30 dB onder de muziek');
    });

    test('boven 19,4 kHz (Opus, mp3 320) zoekt hij niet: daar kan een master filteren', () {
      expect(ruisKlif(_staat(_klif(96000, 20500, -82), 96000), -20), isNull);
    });

    group('in de meting', () {
      // Het gemiddelde ziet de klif niet (spetters erboven, zoals bij Ricky Martin), de mediaan wel.
      final gespetterd96 = _klif(96000, 16900, -50), mediaan96 = _klif(96000, 16900, -82);

      test('DE KERN: een 24/96 met de klif van Emotion is afgekapt', () {
        final o = _vol(sr: 96000, bits: 24, gemiddeld: gespetterd96, mediaan: mediaan96);
        expect(o.band, Bandbreedte.afgekapt);
        expect(o.afkapHz, inInclusiveRange(16800, 17300));
        expect(o.isNep, isTrue);
        expect(waarom(o), startsWith('afgekapt op 1'));
      });

      test('ook een 24/44,1 (Toni Braxton)', () {
        final o = _vol(
            sr: 44100, bits: 24, gemiddeld: _klif(44100, 16900, -50), mediaan: _klif(44100, 16900, -82));
        expect(o.band, Bandbreedte.afgekapt);
      });

      test('maar nooit bij een cd: die blijft altijd staan (hooguit vermoedelijk)', () {
        final o = _vol(
            sr: 44100, bits: 16, gemiddeld: _klif(44100, 16900, -50), mediaan: _klif(44100, 16900, -82));
        expect(o.band, Bandbreedte.vermoedelijk);
        expect(o.isNep, isFalse);
      });
    });
  });

  group('de keuring: een kop die meer belooft dan bewezen is', () {
    test('DE KERN: Emotion — iets boven 24,5 kHz maar geen echte hi-res: telt als cd, en verliest van je cd', () {
      final emotion = _k(96000, _emotion), cd = _k(44100, _cd);
      expect(emotion.klasse, Klasse.cd);
      expect(emotion.onbewezen, isTrue);
      // Zijn 24 bits in gebruik tellen pas na de nultoets ([metNultoets]); niet gemeten bewijst boven 48 kHz niets: daar
      // beslist de strenge meting, en die zei nee.
      for (final nul in [null, Nuluitkomst.anders]) {
        final e = metNultoets(emotion, cd, nul);
        expect(e.onbewezen, isTrue, reason: '$nul');
        expect(vergelijkKwaliteit(e, cd), lessThan(0), reason: '$nul');
        expect(vergelijkKwaliteit(cd, e), greaterThan(0), reason: '$nul');
      }
    });

    test('echte hi-res blijft hi-res en wint', () {
      final echt = _k(96000, _echteHires);
      expect(echt.klasse, Klasse.hires);
      expect(echt.onbewezen, isFalse);
      expect(vergelijkKwaliteit(echt, _k(44100, _cd)), greaterThan(0));
    });

    test('een oordeel van vóór de strenge meting wordt niet stilletjes cd: dat wacht op de meter', () {
      expect(_k(96000, _oudHires).klasse, Klasse.hires);
    });

    test('een cd belooft niets meer dan cd', () {
      expect(_k(44100, _cd).onbewezen, isFalse);
      expect(_k(44100, null).onbewezen, isFalse, reason: 'niet gemeten');
    });

    test('24 bit tot 48 kHz: onbewezen tot de nultoets je cd erin ziet — niet gemeten blijft gelijk', () {
      final diep = _k(44100, _vierentwintig), cd = _k(44100, _cd);
      expect(diep.onbewezen, isTrue);
      expect(diep.diep, isTrue);
      expect(vergelijkKwaliteit(metNultoets(diep, cd, Nuluitkomst.bron), cd), greaterThan(0));
      expect(metNultoets(diep, cd, null).onbewezen, isFalse, reason: 'een meting die niet draaide, bewijst niets');
      expect(vergelijkKwaliteit(metNultoets(diep, cd, null), cd), 0);
      expect(metNultoets(diep, cd, Nuluitkomst.anders).onbewezen, isTrue);
      expect(vergelijkKwaliteit(metNultoets(diep, cd, Nuluitkomst.anders), cd), lessThan(0));
    });

    test('alleen tegen een schone kopie: tegen een cd met een muur rond 20 kHz blijft het gelijk', () {
      final cdMuur = _k(44100, _cdMuur);
      expect(vergelijkKwaliteit(metNultoets(_k(96000, _emotion), cdMuur, null), cdMuur), 0);
    });

    test('een kop die liegt, is iets anders ([Kwaliteit.kopLiegt]): die is niet "onbewezen"', () {
      expect(_k(44100, _opgeblazen).onbewezen, isFalse);
      expect(_k(44100, _opgeblazen).kopLiegt, isTrue);
    });
  });

  group('de keuring met bestanden', () {
    late Directory map;
    setUp(() {
      map = Directory.systemTemp.createTempSync('dm_enkel_echt_k_');
      resetEchtheidVoorTest();
    });
    tearDown(() {
      resetEchtheidVoorTest();
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    File f(String naam, int hz, int bits, int md5, {Map<String, String> tags = const {}}) =>
        File('${map.path}${Platform.pathSeparator}$naam')..writeAsBytesSync(_flac(hz: hz, bits: bits, md5: md5, tags: tags));

    Voorkennis kennis(
            {Set<File> vast = const {},
            Map<File, Echtheidsoordeel> oordelen = const {},
            Map<(File, File), Nuluitkomst> nul = const {}}) =>
        (
          vast: {for (final v in vast) sleutelVoor(v.path)},
          oordelen: {for (final e in oordelen.entries) echtheidSleutelVoor(e.key.path): e.value},
          kapot: <String>{},
          nul: {for (final e in nul.entries) nulSleutel(e.key.$1.path, e.key.$2.path): e.value},
        );

    test('DE KERN: bij gelijke stand wint een echte cd (16/44,1) van een onbewezen kop — ook tegen je eigen keuze', () {
      final cd = f('cd.flac', 44100, 16, 1), muur = f('muur.flac', 44100, 24, 50);
      final k = kennis(vast: {muur}, oordelen: {muur: _muur24});
      expect(firstIsBetter(cd, muur, kennis: k), isTrue);
      expect(firstIsBetter(muur, cd, kennis: k), isFalse);
    });

    test('Emotion als bestand: je cd wint, ook als de "studio" je keuze was en de nultoets nooit draaide', () {
      final cd = f('cd.flac', 44100, 16, 1), emotion = f('emotion.flac', 96000, 24, 80);
      final k = kennis(vast: {emotion}, oordelen: {emotion: _emotion, cd: _cd});
      expect(firstIsBetter(cd, emotion, kennis: k), isTrue);
      expect(firstIsBetter(emotion, cd, kennis: k), isFalse);
      // Echte hi-res wint wel.
      final echt = kennis(oordelen: {emotion: _echteHires, cd: _cd});
      expect(firstIsBetter(emotion, cd, kennis: echt), isTrue);
    });

    test('alleen een echte cd-kop: een 16/48 wint de gelijke stand zo niet', () {
      final cd48 = f('cd48.flac', 48000, 16, 1), muur = f('muur.flac', 44100, 24, 50);
      expect(firstIsBetter(muur, cd48, kennis: kennis(vast: {muur}, oordelen: {muur: _muur24})), isTrue,
          reason: 'dan beslist je keuze, zoals vroeger');
    });

    test('een 24/44,1 van een officiële winkel is bewezen: die verliest niet van je cd', () {
      final cd = f('cd.flac', 44100, 16, 1);
      final tidal = f('tidal.flac', 44100, 24, 70, tags: {'TIDAL_TRACK_ID': '12345'});
      final kaal = f('kaal.flac', 44100, 24, 90);
      final k = kennis(
          vast: {tidal, kaal},
          oordelen: {tidal: _vierentwintig, kaal: _vierentwintig, cd: _cd},
          nul: {(tidal, cd): Nuluitkomst.anders, (kaal, cd): Nuluitkomst.anders});
      expect(firstIsBetter(tidal, cd, kennis: k), isTrue, reason: 'gelijk, en dan wint je keuze');
      expect(firstIsBetter(cd, tidal, kennis: k), isFalse);
      expect(firstIsBetter(cd, kaal, kennis: k), isTrue, reason: 'zonder bron: een andere master, niet bewezen');
    });

    test('maar een muur rond 20 kHz blijft onbewezen, ook van een winkel', () {
      final cd = f('cd.flac', 44100, 16, 1);
      final tidal = f('tidal.flac', 44100, 24, 70, tags: {'TIDAL_TRACK_ID': '12345'});
      expect(firstIsBetter(cd, tidal, kennis: kennis(vast: {tidal}, oordelen: {tidal: _muur24})), isTrue);
      expect(firstIsBetter(tidal, cd, kennis: kennis(vast: {tidal}, oordelen: {tidal: _muur24})), isFalse);
    });

    test('boven 48 kHz beslist de meter, ook van een winkel', () {
      final cd = f('cd.flac', 44100, 16, 1);
      final tidal = f('tidal96.flac', 96000, 24, 75, tags: {'TIDAL_TRACK_ID': '12345'});
      final k = kennis(vast: {tidal}, oordelen: {tidal: _emotion, cd: _cd});
      expect(firstIsBetter(cd, tidal, kennis: k), isTrue);
      expect(firstIsBetter(tidal, cd, kennis: k), isFalse);
    });

    test('whyBetter zegt waarom', () {
      final cd = f('cd.flac', 44100, 16, 1), muur = f('muur.flac', 44100, 24, 50);
      onthoudOordeelVanPc(muur.path, _muur24);
      expect(whyBetter(cd, muur), 'een echte cd boven een kop die meer belooft dan bewezen is (geen echte hi-res of studio gemeten)');
      onthoudOordeelVanPc(cd.path, _cd);
      expect(whyBetter(cd, muur), startsWith('een eerlijke kopie boven een kop die meer belooft dan bewezen is'));
    });
  });

  group('het bewijs per soort', () {
    Soortbewijs studio(Echtheidsoordeel? o, {int hz = 44100, int bits = 24, bool officieel = false, bool bron = false,
            bool ongemeten = false}) =>
        soortBewijs(Kopiesoort.studio, o,
            kopHz: hz, kopBits: bits, officieel: officieel, nultoetsBron: bron, nultoetsOngemeten: ongemeten);

    test('een cd is altijd bewezen', () {
      expect(soortBewijs(Kopiesoort.cd, null, kopHz: 0, kopBits: 0).stand, Bewijsstand.bewezen);
      expect(soortBewijs(Kopiesoort.cd, _cdMuur, kopHz: 44100, kopBits: 16).stand, Bewijsstand.bewezen);
    });

    test('niet gemeten is wachten, geen nee', () {
      expect(studio(null).stand, Bewijsstand.ongemeten);
      expect(studio(_oudHires, hz: 96000).stand, Bewijsstand.ongemeten, reason: 'nog niet streng gemeten');
      expect(studio(_vierentwintig, ongemeten: true).stand, Bewijsstand.ongemeten);
      expect(studio(_vierentwintig, ongemeten: true).waarom, contains('nultoets'));
    });

    test('studio boven 48 kHz: alleen echte inhoud boven 24,5 kHz', () {
      expect(studio(_echteHires, hz: 96000).stand, Bewijsstand.bewezen);
      final emotion = studio(_emotion, hz: 96000);
      expect(emotion.stand, Bewijsstand.onbewezen);
      expect(emotion.waarom, contains('nauwelijks iets'));
      expect(studio(_emotion, hz: 96000, officieel: true).stand, Bewijsstand.onbewezen,
          reason: 'boven 48 kHz beslist de meter, ook van een winkel');
    });

    test('studio tot 48 kHz: een officiële bron of de nultoets', () {
      expect(studio(_vierentwintig, officieel: true).stand, Bewijsstand.bewezen);
      expect(studio(_vierentwintig, bron: true).stand, Bewijsstand.bewezen);
      final kaal = studio(_vierentwintig, hz: 48000);
      expect(kaal.stand, Bewijsstand.onbewezen);
      expect(kaal.waarom, '24/48 zonder officiële bron, en de nultoets zag je cd er niet in');
      expect(studio(_cd, bits: 16).stand, Bewijsstand.onbewezen, reason: '16 bit is geen studio');
    });

    test('16 bit is nooit een studio: ook niet van een winkel, door de nultoets, of wachtend op de nultoets', () {
      expect(studio(_cd, bits: 16, officieel: true).stand, Bewijsstand.onbewezen);
      expect(studio(_cd, bits: 16, bron: true).stand, Bewijsstand.onbewezen);
      expect(studio(_cd, bits: 16, ongemeten: true).stand, Bewijsstand.onbewezen, reason: 'niets om op te wachten');
    });

    test('nep, kapot of een vermoedelijke muur: nooit bewezen, ook niet officieel', () {
      expect(studio(_muur24, officieel: true).stand, Bewijsstand.onbewezen);
      expect(studio(_opgeblazen, officieel: true).stand, Bewijsstand.onbewezen);
      const kapot = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.onbekend,
          band: Bandbreedte.doorlopend,
          gebruikteBits: 24,
          integriteit: Integriteit.fout);
      expect(studio(kapot, officieel: true).stand, Bewijsstand.onbewezen);
    });

    test('vinyl: het plaatspoor', () {
      Soortbewijs vinyl(Echtheidsoordeel? o, double? stilste) =>
          soortBewijs(Kopiesoort.vinyl, o, kopHz: 96000, kopBits: 24, stilste: stilste);
      expect(vinyl(_echteHires, -61).stand, Bewijsstand.bewezen);
      expect(vinyl(_echteHires, -61).waarom, 'groefruis: nergens stiller dan -61 dB');
      expect(vinyl(_echteHires, -200).stand, Bewijsstand.onbewezen);
      expect(vinyl(_echteHires, null).stand, Bewijsstand.ongemeten);
      expect(vinyl(_muur24, -61).stand, Bewijsstand.onbewezen, reason: 'een muur rond 20 kHz is geen bewijs');
      const klif = Echtheidsoordeel(
          bits: Bitdiepte.spreektNietTegen,
          boven: Bovenband.onbekend,
          band: Bandbreedte.doorlopend,
          gebruikteBits: 24,
          klif: (hz: 20000, db: 58, na: -117));
      expect(vinyl(klif, -61).stand, Bewijsstand.onbewezen, reason: 'een klif met digitale stilte erboven');
    });

    test('vinyl en Discogs: een zekere nee wint van groefruis; weet Discogs het niet, dan het plaatspoor', () {
      Soortbewijs vinyl(Echtheidsoordeel? o, double? stilste, bool? opVinyl) =>
          soortBewijs(Kopiesoort.vinyl, o, kopHz: 96000, kopBits: 24, stilste: stilste, opVinyl: opVinyl);
      final nee = vinyl(_echteHires, -58, false);
      expect(nee.stand, Bewijsstand.onbewezen);
      expect(nee.waarom, 'bestaat niet op vinyl volgens Discogs');
      expect(vinyl(null, null, false).stand, Bewijsstand.onbewezen, reason: 'ook niet gemeten: Discogs is zeker');
      expect(vinyl(_echteHires, -58, null).stand, Bewijsstand.bewezen, reason: 'houden tot Discogs beslist');
      expect(vinyl(_echteHires, -58, true).stand, Bewijsstand.bewezen);
      expect(vinyl(_echteHires, -200, true).stand, Bewijsstand.onbewezen, reason: 'een ja bewijst de kopie niet');
      expect(soortBewijs(Kopiesoort.studio, _echteHires, kopHz: 96000, kopBits: 24, opVinyl: false).stand,
          Bewijsstand.bewezen, reason: 'alleen voor vinyl');
      expect(soortBewijs(Kopiesoort.cd, null, kopHz: 0, kopBits: 0, opVinyl: false).stand, Bewijsstand.bewezen);
    });
  });

  group('een officiële winkel in de tags', () {
    test('TIDAL, Qobuz, HDtracks', () {
      expect(officieleBronUitTags({'tidal_track_id': '123'}), isTrue);
      expect(officieleBronUitTags({'qobuztrackid': '456'}), isTrue);
      expect(officieleBronUitTags({'qobuz url': 'x'}), isTrue);
      expect(officieleBronUitTags({'url': 'https://www.qobuz.com/be-nl/album/x'}), isTrue);
      expect(officieleBronUitTags({'page_url': 'https://play.qobuz.com/track/1'}), isTrue);
      expect(officieleBronUitTags({'hdtracks': 'www.hdtracks.com'}), isTrue);
    });

    test('een albumtekst van Qobuz in COMMENT, of een Amazon-link: niet', () {
      expect(officieleBronUitTags({'comment': 'Bekijk dit album op qobuz.com/album/x'}), isFalse);
      expect(officieleBronUitTags({'url': 'https://www.amazon.com/dp/x'}), isFalse);
      expect(officieleBronUitTags(const {}), isFalse);
    });
  });

  group('met echte bestanden', () {
    late Directory root;
    late String sep, anker, cd;
    File schrijf(String pad, Uint8List bytes) {
      final f = File(pad);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
      return f;
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('dm_enkel_echt_');
      sep = Platform.pathSeparator;
      anker = '${root.path}${sep}Albums${sep}Seal${sep}Soul${sep}01 - A Change Is Gonna Come.flac';
      cd = '${root.path}${sep}Albums${sep}Seal${sep}Soul (cd)${sep}01 - A Change Is Gonna Come.flac';
      versies.wis();
      resetSoortenVoorToets();
      resetEchtheidVoorTest();
      resetNultoetsVoorTest();
    });
    tearDown(() {
      versies.wis();
      resetSoortenVoorToets();
      resetEchtheidVoorTest();
      resetNultoetsVoorTest();
      vinylVolgensDiscogs = null;
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    String dubbel() => '${root.path}${sep}_dubbel';
    List<File> inDubbel() => Directory(dubbel()).existsSync()
        ? Directory(dubbel()).listSync(recursive: true).whereType<File>().toList()
        : const [];

    Future<Nuloordeel?> Function(String, String) zegt(Nuluitkomst u) =>
        (k, c) async => (uitkomst: u, punten: [_p(0, 0.4, -40.2, -52.9), _p(0, 0.4, -39.8, -52.1)]);

    group('bij binnenkomst', () {
      late File binnen;
      setUp(() {
        schrijf(anker, _flac(hz: 44100, bits: 16, md5: 1));
        zetSoort(anker, Kopiesoort.cd);
        onthoudOordeelVanPc(anker, _cd);
        binnen = schrijf('${root.path}${sep}_keuring${sep}a${sep}01.flac', _flac(hz: 44100, bits: 24, md5: 40));
        onthoudOordeelVanPc(binnen.path, _vierentwintig);
      });
      const bron = r'x\Seal - Soul (2008) [24-44]\01 - A Change Is Gonna Come.flac';

      test('DE KERN: een andere master in 24 bit zonder bron is geen studio: geen versie naast je cd', () {
        onthoudNultoets(binnen.path, anker, Nuluitkomst.anders);
        final plan = versieplanVoor(binnen, anker, bron);
        expect(plan.soort, Kopiesoort.cd);
        expect(plan.isVersie, isFalse);
        expect(firstIsBetter(binnen, File(anker)), isFalse);
        expect(firstIsBetter(File(anker), binnen), isTrue, reason: 'je cd blijft');
      });

      test('van TIDAL, of je cd erin bewezen: wel een studio', () {
        onthoudNultoets(binnen.path, anker, Nuluitkomst.anders);
        expect(versieplanVoor(binnen, anker, 'TIDAL 12345').soort, Kopiesoort.studio);
        expect(versieplanVoor(binnen, anker, 'TIDAL 12345').isVersie, isTrue);
        resetNultoetsVoorTest();
        onthoudNultoets(binnen.path, anker, Nuluitkomst.bron);
        expect(versieplanVoor(binnen, anker, bron).soort, Kopiesoort.studio);
      });

      test('de nultoets draaide niet: dan wacht hij als studio', () {
        expect(versieplanVoor(binnen, anker, bron).soort, Kopiesoort.studio);
      });

      test('24 bit waar de nultoets niet over beslist (niet doorlopend gemeten): geen studio, niets om op te wachten', () {
        onthoudOordeelVanPc(
            binnen.path,
            const Echtheidsoordeel(
                bits: Bitdiepte.spreektNietTegen, boven: Bovenband.onbekend, band: Bandbreedte.onbekend, gebruikteBits: 24));
        expect(versieplanVoor(binnen, anker, bron).soort, Kopiesoort.cd);
      });

      test('ook het nummer zelf: een onbewezen studio telt als cd, en een echte cd die binnenkomt vervangt hem', () {
        final studio = '${root.path}${sep}Albums${sep}Seal${sep}Soul${sep}02 - Its A Mans Mans Mans World.flac';
        schrijf(studio, _flac(hz: 44100, bits: 24, md5: 20));
        zetSoort(studio, Kopiesoort.studio);
        onthoudOordeelVanPc(studio, _vierentwintig);
        final cdIn = schrijf('${root.path}${sep}_keuring${sep}c${sep}02.flac', _flac(hz: 44100, bits: 16, md5: 21));
        onthoudOordeelVanPc(cdIn.path, _cd);
        onthoudNultoets(studio, cdIn.path, Nuluitkomst.anders);
        final plan = versieplanVoor(cdIn, studio, r'x\Seal - Soul (cd)\02.flac');
        expect(plan.ankerSoort, Kopiesoort.cd);
        expect(plan.isVersie, isFalse);
        expect(firstIsBetter(cdIn, File(studio)), isTrue);
      });

      test('Emotion: een 24/96 zonder echte hi-res is geen studio', () {
        final emotion =
            schrijf('${root.path}${sep}_keuring${sep}b${sep}10.flac', _flac(hz: 96000, bits: 24, md5: 60));
        onthoudOordeelVanPc(emotion.path, _emotion);
        expect(versieplanVoor(emotion, anker, r'x\Survivor [24-96]\10 - Emotion.flac').soort, Kopiesoort.cd);
        onthoudOordeelVanPc(emotion.path, _echteHires);
        expect(versieplanVoor(emotion, anker, r'x\Survivor [24-96]\10 - Emotion.flac').soort, Kopiesoort.studio);
      });
    });

    group('de opruiming bij de start', () {
      void studioMetCd({Map<String, String> tags = const {}}) {
        schrijf(anker, _flac(hz: 44100, bits: 24, md5: 10, tags: tags));
        schrijf(cd, _flac(hz: 44100, bits: 16, sec: 201, md5: 100));
        onthoudOordeelVanPc(anker, _vierentwintig);
        onthoudOordeelVanPc(cd, _cd);
        zetSoort(anker, Kopiesoort.studio);
        versies.voegToe(anker, Versie(pad: cd, soort: Kopiesoort.cd, persing: '', sindsMs: 1),
            ankerSoort: Kopiesoort.studio);
        zetSoort(cd, Kopiesoort.cd);
      }

      test('DE KERN: het nummer is een onbewezen studio met je cd ernaast — naar _dubbel, je cd is weer het nummer',
          () async {
        studioMetCd();
        meetNultoets = zegt(Nuluitkomst.anders);
        final regels = <String>[];
        final r = await eenPerSoort(dubbel: dubbel(), log: regels.add);
        expect(r.onbewezen, 1);
        expect(readFlacTags(File(anker))?.bitsPerSample, 16, reason: 'je cd op de plek van het nummer');
        expect(soortVoor(anker)?.soort, Kopiesoort.cd);
        expect(versies.versiesVan(anker), isEmpty);
        expect(inDubbel(), hasLength(1), reason: 'niets gewist: 30 dagen in _dubbel');
        expect(readFlacTags(inDubbel().single)?.bitsPerSample, 24);
        expect(regels.join('\n'), contains('is geen bewezen studio'));
        expect(regels.join('\n'), contains('(enkel echt)'));
      });

      test('van TIDAL: bewezen, en hij blijft', () async {
        studioMetCd(tags: {'TIDAL_TRACK_ID': '12345'});
        meetNultoets = zegt(Nuluitkomst.anders);
        final r = await eenPerSoort(dubbel: dubbel());
        expect(r.onbewezen, 0);
        expect(readFlacTags(File(anker))?.bitsPerSample, 24);
        expect(versies.versiesVan(anker).single.pad, cd);
        expect(inDubbel(), isEmpty);
      });

      test('zonder nultoetsmeter: niets gemeten, niets verplaatst', () async {
        studioMetCd();
        final r = await eenPerSoort(dubbel: dubbel());
        expect(r.onbewezen, 0);
        expect(readFlacTags(File(anker))?.bitsPerSample, 24);
        expect(inDubbel(), isEmpty);
      });

      test('een vinyl-versie die digitaal stil wordt en geen echte hi-res is: naar _dubbel, je cd blijft', () async {
        final vinyl = '${root.path}${sep}Albums${sep}Seal${sep}Soul (vinyl)${sep}01 - A Change Is Gonna Come.flac';
        schrijf(anker, _flac(hz: 44100, bits: 16, md5: 1));
        schrijf(vinyl, _flac(hz: 96000, bits: 24, sec: 201, md5: 200));
        onthoudOordeelVanPc(anker, _cd);
        onthoudOordeelVanPc(vinyl, _emotion);
        zetSoort(anker, Kopiesoort.cd);
        versies.voegToe(anker, Versie(pad: vinyl, soort: Kopiesoort.vinyl, persing: 'LP', sindsMs: 1),
            ankerSoort: Kopiesoort.cd);
        zetSoort(vinyl, Kopiesoort.vinyl);
        final regels = <String>[];
        final r = await eenPerSoort(
            dubbel: dubbel(), log: regels.add, stilte: (p) async => (stilste: -200.0, seconden: 200.0));
        expect(r.onbewezen, 1);
        expect(versies.versiesVan(anker), isEmpty);
        expect(readFlacTags(File(anker))?.bitsPerSample, 16);
        expect(inDubbel(), hasLength(1));
        expect(regels.join('\n'), contains('geen plaatspoor'));
      });

      test('een vinyl met groefruis: bewezen, en hij blijft', () async {
        final vinyl = '${root.path}${sep}Albums${sep}Seal${sep}Soul (vinyl)${sep}01 - A Change Is Gonna Come.flac';
        schrijf(anker, _flac(hz: 44100, bits: 16, md5: 1));
        schrijf(vinyl, _flac(hz: 96000, bits: 24, sec: 201, md5: 200));
        onthoudOordeelVanPc(anker, _cd);
        onthoudOordeelVanPc(vinyl, _echteHires);
        zetSoort(anker, Kopiesoort.cd);
        versies.voegToe(anker, Versie(pad: vinyl, soort: Kopiesoort.vinyl, persing: 'LP', sindsMs: 1),
            ankerSoort: Kopiesoort.cd);
        zetSoort(vinyl, Kopiesoort.vinyl);
        final r = await eenPerSoort(
            dubbel: dubbel(), stilte: (p) async => (stilste: p == vinyl ? -58.0 : -200.0, seconden: 200.0));
        expect(r.onbewezen, 0);
        expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
        expect(inDubbel(), isEmpty);
      });

      test('gelijke stand: een "vinyl" die digitaal stil wordt, verliest van je cd — ook als hij het nummer is', () async {
        schrijf(anker, _flac(hz: 44100, bits: 16, md5: 1));
        schrijf(cd, _flac(hz: 44100, bits: 16, sec: 201, md5: 100));
        onthoudOordeelVanPc(anker, _cd);
        onthoudOordeelVanPc(cd, _cd);
        zetSoort(anker, Kopiesoort.vinyl);
        versies.voegToe(anker, Versie(pad: cd, soort: Kopiesoort.cd, persing: '', sindsMs: 1),
            ankerSoort: Kopiesoort.vinyl);
        zetSoort(cd, Kopiesoort.cd);
        final r = await eenPerSoort(dubbel: dubbel(), stilte: (p) async => (stilste: -200.0, seconden: 200.0));
        expect(r.onbewezen, 1);
        expect(readFlacTags(File(anker))?.duration?.inSeconds, 201, reason: 'je cd op de plek van het nummer');
        expect(readFlacTags(inDubbel().single)?.duration?.inSeconds, 200, reason: 'de "vinyl" naar _dubbel');
      });

      group('Discogs', () {
        String vinyl() => '${root.path}${sep}Albums${sep}Seal${sep}Soul (vinyl)${sep}01 - A Change Is Gonna Come.flac';
        const tags = {'ARTIST': 'Seal', 'TITLE': 'A Change Is Gonna Come'};
        void vinylNaastCd({required int hz, required int bits, required Echtheidsoordeel oordeel}) {
          schrijf(anker, _flac(hz: 44100, bits: 16, md5: 1));
          schrijf(vinyl(), _flac(hz: hz, bits: bits, sec: 201, md5: 200, tags: tags));
          onthoudOordeelVanPc(anker, _cd);
          onthoudOordeelVanPc(vinyl(), oordeel);
          zetSoort(anker, Kopiesoort.cd);
          versies.voegToe(anker, Versie(pad: vinyl(), soort: Kopiesoort.vinyl, persing: 'LP', sindsMs: 1),
              ankerSoort: Kopiesoort.cd);
          zetSoort(vinyl(), Kopiesoort.vinyl);
        }

        test('DE KERN: een vinyl van een nummer dat nooit op vinyl verscheen — naar _dubbel, ook met groefruis', () async {
          vinylNaastCd(hz: 44100, bits: 16, oordeel: _cd);
          final gevraagd = <String>[];
          vinylVolgensDiscogs = (a, t) {
            gevraagd.add('$a — $t');
            return false;
          };
          final regels = <String>[];
          final r = await eenPerSoort(
              dubbel: dubbel(), log: regels.add, stilte: (p) async => (stilste: -58.0, seconden: 200.0));
          expect(gevraagd, contains('Seal — A Change Is Gonna Come'), reason: 'met de artiest en titel uit zijn tags');
          expect(r.onbewezen, 1);
          expect(versies.versiesVan(anker), isEmpty);
          expect(readFlacTags(File(anker))?.bitsPerSample, 16, reason: 'je cd blijft het nummer');
          expect(inDubbel(), hasLength(1), reason: 'niets gewist: 30 dagen in _dubbel');
          expect(regels.join('\n'), contains('bestaat niet op vinyl volgens Discogs'));
        });

        test('weet Discogs het niet, dan blijft hij (het plaatspoor beslist)', () async {
          vinylNaastCd(hz: 44100, bits: 16, oordeel: _cd);
          vinylVolgensDiscogs = (a, t) => null;
          final r = await eenPerSoort(dubbel: dubbel(), stilte: (p) async => (stilste: -58.0, seconden: 200.0));
          expect(r.onbewezen, 0);
          expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
          expect(inDubbel(), isEmpty);
        });

        test('is hij digitaal een bewezen studio (echte hi-res), dan blijft hij — als studio', () async {
          vinylNaastCd(hz: 96000, bits: 24, oordeel: _echteHires);
          vinylVolgensDiscogs = (a, t) => false;
          final r = await eenPerSoort(dubbel: dubbel(), stilte: (p) async => (stilste: -58.0, seconden: 200.0));
          expect(r.onbewezen, 1);
          expect(inDubbel(), isEmpty);
          final v = versies.versiesVan(anker).single;
          expect(v.soort, Kopiesoort.studio);
          expect(soortVoor(v.pad)?.soort, Kopiesoort.studio);
        });
      });
    });

    group('de losse nummers', () {
      String los(String naam, int bits, int md5, {Map<String, String> tags = const {}, int hz = 44100}) =>
          schrijf('${root.path}${sep}Singles$sep$naam.flac', _flac(hz: hz, bits: bits, md5: md5, tags: tags)).path;

      test('DE KERN: een studio zonder bewijs heet voortaan cd; van TIDAL blijft hij studio', () async {
        final kaal = los('Seal - Kiss From A Rose', 24, 1);
        final tidal = los('Seal - Crazy', 24, 30, tags: {'TIDAL_TRACK_ID': '777'});
        final ongemeten = los('Seal - Prayer For The Dying', 24, 60);
        final bezig = los('Seal - Killer', 24, 90);
        for (final p in [kaal, tidal, ongemeten, bezig]) {
          zetSoort(p, Kopiesoort.studio);
        }
        for (final p in [kaal, tidal, bezig]) {
          onthoudOordeelVanPc(p, _vierentwintig);
        }
        final regels = <String>[];
        expect(await herkeurLosseSoorten(inGebruik: (p) => p == bezig, log: regels.add), 1);
        expect(soortVoor(kaal)?.soort, Kopiesoort.cd);
        expect(soortVoor(tidal)?.soort, Kopiesoort.studio);
        expect(soortVoor(ongemeten)?.soort, Kopiesoort.studio, reason: 'niet gemeten: wachten op de meter');
        expect(soortVoor(bezig)?.soort, Kopiesoort.studio, reason: 'speelt: de volgende keer');
        expect(regels.single, contains('Kiss From A Rose'));
        expect(regels.single, contains('telt als cd (enkel echt)'));
        // Een tweede keer, terwijl hij nog speelt: niets meer te doen. Speelt hij niet meer, dan hij ook.
        expect(await herkeurLosseSoorten(inGebruik: (p) => p == bezig), 0);
        expect(await herkeurLosseSoorten(), 1);
        expect(soortVoor(bezig)?.soort, Kopiesoort.cd);
      });

      test('uit een mp3 (afgekapt): zonder soort', () async {
        final mp3 = los('Destin', 24, 5);
        zetSoort(mp3, Kopiesoort.studio);
        onthoudOordeelVanPc(
            mp3,
            const Echtheidsoordeel(
                bits: Bitdiepte.spreektNietTegen,
                boven: Bovenband.onbekend,
                band: Bandbreedte.afgekapt,
                gebruikteBits: 24,
                afkapHz: 16000,
                wandDb: 60));
        expect(await herkeurLosseSoorten(), 1);
        expect(soortVoor(mp3), isNull);
      });

      test('vinyl: groefruis blijft, digitaal stil wordt cd', () async {
        final plaat = los('Blue - Guilty', 24, 7, hz: 96000), stil = los('Blue - One Love', 16, 9);
        zetSoort(plaat, Kopiesoort.vinyl);
        zetSoort(stil, Kopiesoort.vinyl);
        onthoudOordeelVanPc(plaat, _echteHires);
        onthoudOordeelVanPc(stil, _cd);
        final gemeten = <String>[];
        final n = await herkeurLosseSoorten(stilte: (p) async {
          gemeten.add(p);
          return (stilste: p == plaat ? -55.0 : -200.0, seconden: 200.0);
        });
        expect(n, 1);
        expect(soortVoor(plaat)?.soort, Kopiesoort.vinyl);
        expect(soortVoor(stil)?.soort, Kopiesoort.cd);
        expect(gemeten.toSet(), {plaat, stil});
      });

      test('een "vinyl" die digitaal stil wordt maar een studio is (of nog niet streng gemeten): studio', () async {
        final echt = los('Discovery - One More Time', 24, 11, hz: 96000);
        final oud = los('Discovery - Aerodynamic', 24, 13, hz: 96000);
        final nep = los('Discovery - Digital Love', 24, 15, hz: 96000);
        for (final p in [echt, oud, nep]) {
          zetSoort(p, Kopiesoort.vinyl);
        }
        onthoudOordeelVanPc(echt, _echteHires);
        onthoudOordeelVanPc(oud, _oudHires);
        onthoudOordeelVanPc(nep, _emotion);
        expect(await herkeurLosseSoorten(stilte: (p) async => (stilste: -200.0, seconden: 200.0)), 3);
        expect(soortVoor(echt)?.soort, Kopiesoort.studio);
        expect(soortVoor(oud)?.soort, Kopiesoort.studio, reason: 'de strenge meting beslist straks');
        expect(soortVoor(nep)?.soort, Kopiesoort.cd);
      });

      test('Discogs: een zekere nee maakt van een vinyl met groefruis een cd; weet Discogs het niet, dan blijft hij', () async {
        final nee = los('Seal - Crazy (live)', 16, 21, tags: {'ARTIST': 'Seal', 'TITLE': 'Crazy (live)'});
        final weetNiet = los('Seal - Bring It On', 16, 23, tags: {'ARTIST': 'Seal', 'TITLE': 'Bring It On'});
        final zonderTags = los('Seal - Newborn Friend', 16, 25);
        for (final p in [nee, weetNiet, zonderTags]) {
          zetSoort(p, Kopiesoort.vinyl);
          onthoudOordeelVanPc(p, _cd);
        }
        vinylVolgensDiscogs = (a, t) => t == 'Bring It On' ? null : false;
        final regels = <String>[];
        expect(await herkeurLosseSoorten(stilte: (p) async => (stilste: -58.0, seconden: 200.0), log: regels.add), 1);
        expect(soortVoor(nee)?.soort, Kopiesoort.cd);
        expect(soortVoor(weetNiet)?.soort, Kopiesoort.vinyl, reason: 'houden tot Discogs beslist');
        expect(soortVoor(zonderTags)?.soort, Kopiesoort.vinyl, reason: 'zonder artiest en titel valt er niets te vragen');
        expect(regels.single, contains('bestaat niet op vinyl volgens Discogs'));
        // Wat de aanroeper zelf weet, gaat voor wat Discogs al zei; en een ja bewijst de kopie niet.
        expect(soortbewijsVoor(nee, Kopiesoort.vinyl, stilte: (stilste: -58.0, seconden: 200.0), opVinyl: true).stand,
            Bewijsstand.bewezen);
        expect(soortbewijsVoor(weetNiet, Kopiesoort.vinyl, stilte: (stilste: -200.0, seconden: 200.0), opVinyl: true).stand,
            Bewijsstand.onbewezen);
      });

      test('een studio vraagt Discogs niets: alleen bij een vinyl leest hij de tags', () async {
        final s = los('Seal - Prayer For The Dying', 24, 27, tags: {'ARTIST': 'Seal', 'TITLE': 'Prayer For The Dying'});
        final gevraagd = <String>[];
        vinylVolgensDiscogs = (a, t) {
          gevraagd.add(t);
          return false;
        };
        soortbewijsVoor(s, Kopiesoort.studio);
        expect(gevraagd, isEmpty);
        soortbewijsVoor(s, Kopiesoort.vinyl);
        expect(gevraagd, ['Prayer For The Dying']);
      });

      test('een nummer met versies doet de opruiming, niet dit', () async {
        schrijf(anker, _flac(hz: 44100, bits: 24, md5: 10));
        schrijf(cd, _flac(hz: 44100, bits: 16, sec: 201, md5: 100));
        onthoudOordeelVanPc(anker, _vierentwintig);
        zetSoort(anker, Kopiesoort.studio);
        versies.voegToe(anker, Versie(pad: cd, soort: Kopiesoort.cd, persing: '', sindsMs: 1),
            ankerSoort: Kopiesoort.studio);
        expect(await herkeurLosseSoorten(), 0);
        expect(soortVoor(anker)?.soort, Kopiesoort.studio);
      });
    });
  });

  test('aangesloten: bij het landen, bij "heb je die soort al", en bij de start', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
    final online = bron('lib/online.dart'), main = bron('lib/main.dart');
    expect(online,
        contains('zetSoort(pad, bewezenSoortVoor(pad, claim, bron: bronpad, cds: schoneCdsVan(pad, claim)), gekozen: gekozen);'));
    expect(online, contains('        !onbewezen(x.pad, bron: x.bron))) {'));
    expect(online, contains('    return echteSoort(eigen, gemeten(pad)) == soort && !onbewezen(pad);'));
    expect(main, contains('          final los = await herkeurLosseSoorten('));
    expect(main, contains('      bekendeStilte = stiltemeter.bekend;\n      unawaited(stiltemeter.laad());'));
    expect(main, contains("studio/vinyl zonder bewijs telden als cd (enkel echt)"));
    expect(main, contains('  vinylVolgensDiscogs = vinylBestaan.bestaatOpVinyl;'), reason: 'na het laden van wat Discogs weet');
    expect(main.indexOf('  vinylVolgensDiscogs = vinylBestaan.bestaatOpVinyl;'),
        greaterThan(main.indexOf('  await vinylBestaan.laad();')));
  });
}
