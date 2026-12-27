// Een cd-versie die je verwijdert, komt niet terug (Saber, 12-11-2026, Rachid Taha "Diwân (cd)": "deze heb ik verwijderd
// nu al 2 maal, maar blijft terug komen ?? ik wil die niet meer"). De cd-jacht had bij zijn studio-kopie van "Ya Rayah"
// een cd gezocht en als versie bewaard; na het verwijderen had het nummer weer geen cd, en haalde de jacht hem opnieuw.
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/cd_niet_meer.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/organize.dart' show TrackTags;
import 'package:debridmusic/paths.dart' show setAppDirForTest;
import 'package:debridmusic/prullenbak.dart' show heeftPrullenbak;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/soortjacht.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/studio_op_tidal.dart';
import 'package:debridmusic/tidal_beter.dart';
import 'package:debridmusic/tidaler.dart' show Tidaler;
import 'package:debridmusic/twijfel.dart';
import 'package:debridmusic/versie_acties.dart';
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versies.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

/// Een kleine FLAC met een echte kop (10 s, 44,1 kHz); [som] vult de controlesom.
File _flac(String pad, {required int som, int bps = 16}) {
  const sr = 44100;
  final s = Uint8List(34);
  s[0] = 0x10;
  s[2] = 0x10;
  s[10] = (sr >> 12) & 0xff;
  s[11] = (sr >> 4) & 0xff;
  s[12] = ((sr & 0x0f) << 4) | (1 << 1) | (((bps - 1) >> 4) & 0x01);
  s[13] = ((bps - 1) & 0x0f) << 4;
  ByteData.sublistView(s).setUint32(14, sr * 10);
  for (var i = 18; i < 34; i++) {
    s[i] = som;
  }
  return File(pad)
    ..createSync(recursive: true)
    ..writeAsBytesSync([...'fLaC'.codeUnits, 0x80, 0, 0, 34, ...s]);
}

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  late Directory wortel;
  final sep = Platform.pathSeparator;
  String pad(String map, String naam) => '${wortel.path}${sep}Albums${sep}Rachid Taha$sep$map$sep$naam';
  File schrijf(String p) => File(p)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('flac');

  setUp(() {
    wortel = Directory.systemTemp.createTempSync('dm_cd_niet_meer_');
    setAppDirForTest(wortel.path);
    versies.wis();
  });
  tearDown(() async {
    versies.wis();
    for (final soort in Kopiesoort.values) {
      await nietMeerVan(soort).haalWeg(nietMeerVan(soort).alle.toList());
    }
    try {
      wortel.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('de lijst: hoofdletters en schuine strepen tellen niet, bewaren en inlezen', () async {
    final f = File('${wortel.path}${sep}cd_niet_meer.json');
    final l = CdNietMeer(bestand: f);
    await l.zet([r'D:\Muziek\Rachid Taha\Diwân\01 - Ya Rayah.flac']);
    expect(l.bevat('d:/muziek/rachid taha/diwân/01 - ya rayah.flac'), isTrue);
    final terug = CdNietMeer(bestand: f);
    await terug.laad();
    expect(terug.bevat(r'D:\Muziek\Rachid Taha\Diwân\01 - Ya Rayah.flac'), isTrue);
    await terug.haalWeg([r'd:\muziek\rachid taha\diwân\01 - ya rayah.flac']);
    expect(terug.bevat(r'D:\Muziek\Rachid Taha\Diwân\01 - Ya Rayah.flac'), isFalse);
  });

  test('DE KERN: je verwijdert "Diwân (cd)" — het nummer krijgt geen cd meer, de cd-jacht slaat het over', () async {
    final studio = schrijf(pad('Diwân', '01 - Ya Rayah.flac')).path;
    final cd = schrijf(pad('Diwân (cd)', '01 - Ya Rayah.flac')).path;
    versies.voegToe(studio, Versie(pad: cd, soort: Kopiesoort.cd), ankerSoort: Kopiesoort.studio);
    final ander = schrijf(pad('Ole Ole', '01 - Ya Rayah (live).flac')).path;

    final lib = LibraryStore()
      ..configDirOverride = wortel.path
      ..tracks.addAll([Track(path: cd, title: 'Ya Rayah', artist: 'Rachid Taha', album: 'Diwân (cd)')]);
    expect(await lib.removeTracks([cd], fromDisk: true), 1);
    expect(cdNietMeer.bevat(studio), isTrue, reason: 'het nummer waar de cd bij hoorde');
    expect(cdNietMeer.bevat(cd), isFalse);

    final d = DownloadManager(OnlineService(AppSettings()), SoulseekService(AppSettings()), wortel.path, () async {})
      ..twijfel = Twijfellijst('${wortel.path}${sep}twijfel.json')
      ..soortvragen = Soortvragen('${wortel.path}${sep}soortvragen.json')
      ..cdjacht = Soortvragen('${wortel.path}${sep}cdjacht.json', toon: false)
      ..cdjachtNummers = (() => [
            Track(path: studio, title: 'Ya Rayah', artist: 'Rachid Taha', album: 'Diwân'),
            Track(path: ander, title: 'Ya Rayah (live)', artist: 'Rachid Taha', album: 'Ole Ole'),
          ])
      ..cdjachtVanaf = DateTime(2000);
    await d.cdjachtVegen();
    expect(d.cdjacht!.van(studio), isNull, reason: 'je gooide zijn cd weg: niet opnieuw zoeken');
    expect(d.cdjacht!.van(ander), isNotNull, reason: 'een ander nummer zonder cd zoekt hij gewoon');
  });

  test('een studio- of vinylversie weggooien, of een gewoon nummer: geen invloed op de cd-jacht', () async {
    final studio = schrijf(pad('Diwân', '02 - Ida.flac')).path;
    final vinyl = schrijf(pad('Diwân (vinyl)', '02 - Ida.flac')).path;
    versies.voegToe(studio, Versie(pad: vinyl, soort: Kopiesoort.vinyl), ankerSoort: Kopiesoort.studio);
    final los = schrijf(pad('Made in Medina', '01 - Barra Barra.flac')).path;
    final lib = LibraryStore()..configDirOverride = wortel.path;
    await lib.removeTracks([vinyl, los], fromDisk: true);
    expect(cdNietMeer.alle, isEmpty);
  });

  test('aangesloten: zelf om cd vragen heft het op, de jacht en de terugzetter kijken ernaar', () {
    final o = _bron('lib/online.dart');
    expect(o, contains('    if (soort == Kopiesoort.cd) await cdNietMeer.haalWeg([for (final t in te) t.path]);'));
    expect(o, contains('      if (cdNietMeer.bevat(t.path)) {\n        if (v != null) c.verwijder(t.path);\n        continue;\n      }'));
    expect(o, contains('    for (final v in [for (final v in open) if (v.vanzelf && v.soort == Kopiesoort.cd && cdNietMeer.bevat(v.pad)) v]) {'));
    final m = _bron('lib/main.dart');
    expect(m, contains('          cdNodig: (anker) => !heeftSchoneCd(anker) && !cdNietMeer.bevat(anker),'));
    expect(m, contains('  if (mode.owner) await cdNietMeer.laad();'));
  });

  // "deze heb ik al heel veel verwijderd en die blijft maar terug komen ???" (Saber, 27-12-2026, DJ Khaled "Brother").
  // De regel van 12-11 had nooit gewerkt: "Deze versie weggooien" onthield niets, en cd_niet_meer.json bestond niet.
  group('een versie die je zelf weggooit, komt niet terug', () {
    late DownloadManager d;
    late LibraryStore lib;
    final echt = versiePrullenbak;
    setUp(() {
      versiePrullenbak = (paden) async {
        for (final p in paden) {
          File(p).deleteSync();
        }
        return paden.toSet();
      };
      DownloadManager.prullenbak = versiePrullenbak;
      // Niets naar buiten: geen TIDAL, ook niet als tidaler op deze machine staat.
      Tidaler.zetVoorToets(pad: null);
      DownloadManager.studioOpTidalVraag = (artiest, titel, sec) async => StudioOpTidal.onbekend;
      lib = LibraryStore()
        ..configDirOverride = wortel.path
        ..rootPath = wortel.path;
      d = DownloadManager(OnlineService(AppSettings()), SoulseekService(AppSettings()), wortel.path, () async {})
        ..twijfel = Twijfellijst('${wortel.path}${sep}twijfel.json')
        ..soortvragen = Soortvragen('${wortel.path}${sep}soortvragen.json');
    });
    tearDown(() {
      versiePrullenbak = echt;
      DownloadManager.prullenbak = (_) async => {};
      DownloadManager.studioOpTidalVraag = null;
      Tidaler.resetLookup();
    });

    Track nummer(String p, {int bits = 16}) =>
        Track(path: p, title: 'Brother', artist: 'DJ Khaled', album: 'Brother', bitsPerSample: bits);
    const tags = TrackTags(title: 'Brother', artist: 'DJ Khaled', album: 'Brother', trackNo: 1);

    /// Een nummer met ernaast een versie van [soort].
    ({String anker, String versie}) metVersie(Kopiesoort soort) {
      final cd = soort == Kopiesoort.cd;
      final anker = _flac(pad('Brother', '01 - Brother.flac'), som: 1, bps: cd ? 24 : 16).path;
      final versie = _flac(pad('Brother (${soort.naam})', '01 - Brother.flac'), som: 2, bps: cd ? 16 : 24).path;
      versies.voegToe(anker, Versie(pad: versie, soort: soort),
          ankerSoort: cd ? Kopiesoort.studio : Kopiesoort.cd);
      return (anker: anker, versie: versie);
    }

    for (final soort in Kopiesoort.values) {
      test('DE KERN: gooi je de ${soort.naam}-versie weg, dan onthoudt de app dat voor dat nummer', () async {
        final n = metVersie(soort);
        expect(await gooiVersieWeg(lib, nummer(n.anker), n.versie, zelf: true), startsWith('Versie in de prullenbak'));
        expect(File(n.versie).existsSync(), isFalse);
        for (final s in Kopiesoort.values) {
          expect(nietMeerVan(s).bevat(n.anker), s == soort, reason: s.naam);
          expect(soortNietMeer(n.anker, s), s == soort, reason: s.naam);
        }
      }, skip: heeftPrullenbak ? false : 'geen prullenbak op dit systeem');
    }

    test('wat de app zelf weggooit (een nep-studio) onthoudt niets: daar mag een echte voor komen', () async {
      final n = metVersie(Kopiesoort.studio);
      await gooiVersieWeg(lib, nummer(n.anker), n.versie);
      expect(soortNietMeer(n.anker, Kopiesoort.studio), isFalse);
    });

    test('Soulseek: geen studiokandidaten meer, vinyl en cd wel; TIDAL en torrents zoeken geen hi-res meer', () async {
      final n = metVersie(Kopiesoort.studio);
      expect(tidalMinstens(nummer(n.anker)), TidalMinstens.hires);
      await studioNietMeer.zet([n.anker]);
      SoulseekFile k(String p, int bits) =>
          SoulseekFile(username: 'u', filename: p, size: 1, bitDepth: bits, sampleRate: 44100);
      final beter = [k(r'a\Brother.flac', 24), k(r'b\Khaled (Vinyl LP) 24-96\01.flac', 24), k(r'c\Brother.flac', 16)];
      d.laatStudioWeg(n.anker, 'DJ Khaled — Brother', beter);
      expect([for (final x in beter) x.filename[0]], ['b', 'c']);
      expect(soortNietMeer(n.versie, Kopiesoort.studio), isTrue, reason: 'een versie telt als haar nummer');
      expect(tidalMinstens(nummer(n.anker)), TidalMinstens.geenWinst);
      expect(tidalMinstens(nummer(n.anker), verdacht: true), TidalMinstens.cd, reason: 'een nep cd mag nog beter');
    });

    for (final soort in [Kopiesoort.studio, Kopiesoort.vinyl]) {
      test('een ${soort.naam} die toch nog binnenkomt, wordt geen versie en ook niet gevraagd', () async {
        final anker = _flac(pad('Brother', '01 - Brother.flac'), som: 1).path;
        final bronpad = soort == Kopiesoort.vinyl ? r'x\Khaled (Vinyl LP) 24-96\01.flac' : r'x\Khaled\01.flac';
        File binnen(String map, int som) =>
            _flac('${wortel.path}${sep}_keuring$sep$map${sep}01.flac', som: som, bps: 24);
        Future<bool> bewaard(File f) =>
            d.bergOpVoorToets(f, versieplanVoor(f, anker, bronpad), tags, 'Soulseek u');

        await nietMeerVan(soort).zet([anker]);
        final a = binnen('a', 3);
        expect(await bewaard(a), isFalse);
        expect(a.existsSync(), isFalse, reason: 'weg uit de keuringsmap');
        expect(versies.versiesVan(anker), isEmpty);
        var gemeld = 0;
        final b = binnen('b', 4);
        expect(
            await d.bewaarAlsTwijfel(b, anker, .84, 'Soulseek u', tags,
                bronpad: bronpad, nietGevraagd: () => gemeld++),
            isTrue);
        expect(d.twijfel!.van(anker), isNull, reason: 'niet in "Klaar om te kiezen"');
        expect((gemeld, b.existsSync()), (1, false));

        await nietMeerVan(soort).haalWeg([anker]);
        expect(await bewaard(binnen('c', 5)), isTrue, reason: 'anders bewaart de app hem gewoon');
      });
    }

    test('zelf erom vragen heft het op: "Download in …" voor die soort, "Zoek hi-res" voor een studio', () async {
      final anker = _flac(pad('Brother', '01 - Brother.flac'), som: 1).path;
      for (final s in Kopiesoort.values) {
        await nietMeerVan(s).zet([anker]);
      }
      await d.vraagSoort([nummer(anker)], Kopiesoort.studio);
      expect([for (final s in Kopiesoort.values) nietMeerVan(s).bevat(anker)], [false, true, true]);
      await studioNietMeer.zet([anker]);
      await d.zoekBeterVoor([nummer(anker)], alleenHires: true);
      expect(studioNietMeer.bevat(anker), isTrue, reason: 'na het landen zoekt de app uit zichzelf');
      await d.zoekBeterVoor([nummer(anker)]);
      expect(studioNietMeer.bevat(anker), isFalse);
    });

    test('verhuist het nummer, dan gaat het mee — maar niet naar _dubbel', () async {
      final van = pad('Brother', '01 - Brother.flac'), naar = pad('Major Key', '05 - Brother.flac');
      await cdNietMeer.zet([van]);
      versies.herNoem(van, naar);
      expect((cdNietMeer.bevat(van), cdNietMeer.bevat(naar)), (false, true));
      // Een opwaardering landt onder een andere naam: dezelfde opname, ander bestand.
      final wav = pad('Major Key', '05 - Brother.wav');
      versies.verhuisAnker(naar, wav);
      expect((cdNietMeer.bevat(naar), cdNietMeer.bevat(wav)), (false, true));
      versies.herNoem(wav, '${wortel.path}${sep}_dubbel${sep}05 - Brother.wav');
      expect(cdNietMeer.bevat(wav), isTrue, reason: 'het verloren bestand is het nummer niet meer');
    });

    test('verwijder je het hele nummer, dan begint een nieuwe download weer van nul', () async {
      final n = metVersie(Kopiesoort.studio);
      await cdNietMeer.zet([n.anker]);
      lib.tracks.add(nummer(n.anker));
      await lib.verwijderNummers([n.anker], fromDisk: true);
      expect(cdNietMeer.bevat(n.anker), isFalse);
    });

    test('tegelijk bewaren verliest niets', () async {
      final f = File('${wortel.path}${sep}studio_niet_meer.json');
      final l = CdNietMeer(bestand: f);
      final gemeld = <String?>[];
      final echt = debugPrint;
      debugPrint = (z, {wrapWidth}) => gemeld.add(z);
      try {
        await Future.wait([for (var i = 0; i < 20; i++) l.zet(['D:/m/$i.flac'])]);
      } finally {
        debugPrint = echt;
      }
      expect(gemeld, isEmpty, reason: 'schrijvers die elkaar voor de voeten lopen, melden "niet bewaard"');
      final terug = CdNietMeer(bestand: f);
      await terug.laad();
      expect(terug.alle, hasLength(20));
    });

    test('aangesloten: de pc en elk toestel gooien "zelf" weg, de app niet; en de terugzetter kijkt ernaar', () {
      final m = _bron('lib/main.dart');
      expect(m, contains('      laatste = await gooiVersieWeg(lib, x.nummer, x.versie.track.path, zelf: true);\n'));
      expect('zelf: true'.allMatches(m).length, 1, reason: 'de opruimingen van de app onthouden niets');
      expect(m, contains('  if (mode.owner) await studioNietMeer.laad();\n'));
      expect(_bron('lib/lan/server.dart'),
          contains("      'weg' => await gooiVersieWeg(library, anker, v.path, zelf: true),\n"));
      expect(_bron('lib/versie_terugzetter.dart'),
          contains("      if (soortNietMeer(anker, plan.soort)) return 'je gooide deze versie weg';\n"));
    });
  });
}
