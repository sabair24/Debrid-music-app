/// Kiezen volgt de TIDAL-regel, de jacht haalt geen studio van een opname die TIDAL alleen als cd heeft, en één keuze
/// tegelijk per twijfelkopie.
///
/// Saber, 30-11-2026, bij Survivor "Burning Heart" (FLAC 24/48 "Studio", vingerafdruk 0,84): *"Is dit echt ?"* Gemeten:
/// een eerlijke 24/48 van een andere master (0,023 % trager), maar boven 21,5 kHz leeg, en TIDAL heeft de opname alleen
/// in cd-kwaliteit. De nakijker had zo'n studioversie op 27-11 al weggegooid; de jacht haalde dezelfde overzetting op
/// 30-11 opnieuw, Kiezen bood hem aan, Saber bewaarde hem — en Bocelli "Con te partirò" lag vier minuten na Bewaren al in
/// de prullenbak. Twee tikken op Bewaren gaven bovendien twee bit-gelijke versies ("My Generation (2)", 160 MB). Saber:
/// *"ja doe maar"* en *"ja inderdaad doe maar"*.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/organize.dart' show TrackTags;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/studio_op_tidal.dart';
import 'package:debridmusic/twijfel.dart';
import 'package:debridmusic/versies.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

/// Een kleine FLAC met een echte kop (10 s, 44,1 kHz): [bps] 24 is een studiokopie, 16 een cd; [som] vult de
/// controlesom.
File _flac(String pad, {required int som, int extra = 0, int bps = 16}) {
  const sr = 44100;
  const ch = 2;
  final totaal = sr * 10;
  final s = Uint8List(34);
  s[0] = 0x10;
  s[2] = 0x10;
  s[10] = (sr >> 12) & 0xff;
  s[11] = (sr >> 4) & 0xff;
  s[12] = ((sr & 0x0f) << 4) | (((ch - 1) & 0x07) << 1) | (((bps - 1) >> 4) & 0x01);
  s[13] = ((bps - 1) & 0x0f) << 4;
  ByteData.sublistView(s).setUint32(14, totaal);
  for (var i = 18; i < 34; i++) {
    s[i] = som;
  }
  final b = BytesBuilder()
    ..add('fLaC'.codeUnits)
    ..add([0x80, 0, 0, 34])
    ..add(s)
    ..add(List.filled(extra, 7));
  return File(pad)
    ..createSync(recursive: true)
    ..writeAsBytesSync(b.toBytes());
}

SoulseekFile _k(String pad, {int? bits, int? hz}) =>
    SoulseekFile(username: 'u', filename: pad, size: pad.length, bitDepth: bits, sampleRate: hz);

const _burning = TrackTags(
    title: 'Burning Heart (From "Rocky IV" Soundtrack)', artist: 'Survivor', album: 'Survivor Greatest Hits', trackNo: 3);

void main() {
  group('GeenStudioGeheugen', () {
    late Directory map;
    setUp(() => map = Directory.systemTemp.createTempSync('geen_studio_'));
    tearDown(() {
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('een maand geldig, op het pad zonder hoofdletters of schuine streep; heen en terug van schijf', () async {
      var nu = DateTime(2026, 11, 30, 15, 7);
      final g = GeenStudioGeheugen('${map.path}/geen_studio.json', klok: () => nu)
        ..zet(r'D:\Flac music 2024\Survivor\Greatest Hits\03 - Burning Heart.flac');
      expect(g.geldt('d:/flac music 2024/survivor/greatest hits/03 - burning heart.flac'), isTrue);
      expect(g.geldt(r'D:\Flac music 2024\Survivor\Greatest Hits\04 - Eye Of The Tiger.flac'), isFalse);
      expect(GeenStudioGeheugen.geldig, const Duration(days: 30));
      await g.bewaar();
      final terug = GeenStudioGeheugen('${map.path}/geen_studio.json', klok: () => nu);
      await terug.laad();
      expect(terug.geldt(r'D:\Flac music 2024\Survivor\Greatest Hits\03 - Burning Heart.flac'), isTrue);
      nu = nu.add(const Duration(days: 30)).subtract(const Duration(minutes: 1));
      expect(terug.geldt(r'D:\Flac music 2024\Survivor\Greatest Hits\03 - Burning Heart.flac'), isTrue);
      nu = nu.add(const Duration(minutes: 1));
      expect(terug.geldt(r'D:\Flac music 2024\Survivor\Greatest Hits\03 - Burning Heart.flac'), isFalse,
          reason: 'TIDAL kan een hi-res toevoegen: na een maand opnieuw vragen');
      // Verlopen regels verdwijnen bij het bewaren.
      await terug.bewaar();
      final leeg = GeenStudioGeheugen('${map.path}/geen_studio.json', klok: () => nu);
      await leeg.laad();
      expect(leeg.aantal, 0);
    });

    test('een kapot bestand begint leeg; zonder bestand alleen in het geheugen', () async {
      File('${map.path}/geen_studio.json').writeAsStringSync('{kapot');
      final g = GeenStudioGeheugen('${map.path}/geen_studio.json');
      await g.laad();
      expect(g.aantal, 0);
      final los = GeenStudioGeheugen(null)..zet('/m/a.flac');
      await los.bewaar();
      await los.laad();
      expect(los.geldt('/m/a.flac'), isTrue);
    });
  });

  group('de jacht haalt geen studio van een opname die TIDAL alleen als cd heeft', () {
    late Directory map;
    late DownloadManager d;
    setUp(() {
      map = Directory.systemTemp.createTempSync('geen_studio_jacht_');
      d = DownloadManager(OnlineService(AppSettings()), SoulseekService(AppSettings()), map.path, () async {});
    });
    tearDown(() {
      versies.wis();
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('alleenStudio: 24 bit zonder vinyl in het pad; een vinylrip, een cd of een onbekende diepte niet', () {
      expect(alleenStudio(_k(r'music\Survivor\88 Burning Heart.flac', bits: 24, hz: 48000)), isTrue);
      expect(alleenStudio(_k(r'music\Survivor\Burning Heart.flac', bits: 24, hz: 44100)), isTrue);
      expect(alleenStudio(_k(r'music\Survivor - Vital Signs (Vinyl LP 1984) 24-96\03.flac', bits: 24, hz: 96000)), isFalse);
      expect(alleenStudio(_k(r'music\Survivor\Burning Heart.flac', bits: 16, hz: 44100)), isFalse);
      expect(alleenStudio(_k(r'music\Survivor\Burning Heart.flac')), isFalse,
          reason: 'zonder opgave zegt pas het bestand het, en dan vangt de controle bij binnenkomst hem');
    });

    test('DE KERN: TIDAL heeft alleen cd → de studiokandidaten vallen weg, vinyl en cd blijven; anders blijft alles', () {
      const eigen = r'D:\m\Survivor\Greatest Hits\03 - Burning Heart.flac';
      List<SoulseekFile> lijst() => [
            _k(r'a\88 Burning Heart (From Rocky IV Soundtrack) - Survivor.flac', bits: 24, hz: 48000),
            _k(r'b\Survivor [Vinyl] 24-96\03 Burning Heart.flac', bits: 24, hz: 96000),
            _k(r'c\Survivor\03 Burning Heart.flac', bits: 16, hz: 44100),
            _k(r'd\Survivor\03 Burning Heart.flac'),
          ];
      final zonder = lijst();
      d.laatStudioWeg(eigen, 'Survivor — Burning Heart', zonder);
      expect(zonder.length, 4, reason: 'TIDAL weet niets: niets bewezen');
      d.tidalAlleenCd = (p) => p == eigen;
      final met = lijst();
      d.laatStudioWeg(eigen, 'Survivor — Burning Heart', met);
      expect([for (final k in met) k.filename.substring(0, 1)], ['b', 'c', 'd']);
      d.tidalAlleenCd = null;
      d.geenStudio = GeenStudioGeheugen(null)..zet(eigen);
      final onthouden = lijst();
      d.laatStudioWeg(eigen, 'Survivor — Burning Heart', onthouden);
      expect(onthouden.length, 3, reason: 'ook wat TIDAL eerder bij Kiezen, binnenkomst of de nakijker zei');
    });

    test('een versie telt als haar nummer: wat TIDAL van het nummer zei, geldt ook voor de versie', () {
      final eigen = '${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac';
      final studio = '${map.path}/Survivor/Greatest Hits (studio)/03 - Burning Heart.flac';
      versies.voegToe(eigen, Versie(pad: studio, soort: Kopiesoort.studio), ankerSoort: Kopiesoort.cd);
      d.geenStudio = GeenStudioGeheugen(null);
      expect(d.geenStudioOfficieel(studio), isFalse);
      d.onthoudGeenStudio(studio);
      expect(d.geenStudioOfficieel(eigen), isTrue, reason: 'onthouden op het nummer');
      expect(d.geenStudioOfficieel(studio), isTrue);
      d.geenStudio = null;
      d.tidalAlleenCd = (p) => p == eigen;
      expect(d.geenStudioOfficieel(studio), isTrue);
    });

    test('beide jachten (Zoek hi-res en de blijvende) filteren, meteen na hun kandidatenlijst', () {
      final s = _bron('lib/online.dart');
      expect(
          s,
          contains('            k\n      ];\n      laatStudioWeg(t.path, naam, beter);\n      if (beter.isEmpty) {\n'
              "        _log.line('\"\$naam\": geen betere kopie dan wat je hebt');\n"));
      expect(
          s,
          contains('              !jachten.isAfgewezen(t.path, k.username, k.size))\n            k\n      ];\n'
              "      laatStudioWeg(t.path, '\${t.artist} — \${t.title}', beter);\n      if (beter.isEmpty) continue;\n"));
      // Wat TIDAL bij binnenkomst als versie of als gevraagde soort afwees, wordt ook onthouden.
      expect(s, contains("        _log.line('   \$bron: \"\$naam\" — \$geen — weggegooid');\n        onthoudGeenStudio(plan.anker);\n"));
      expect(s, contains('case final geen?) {\n        onthoudGeenStudio(v.pad);\n        return weg(geen);\n'));
    });
  });

  group('Kiezen: TIDAL-regel en één keuze tegelijk', () {
    late Directory map;
    late DownloadManager d;
    late StudioOpTidal tidal;
    late List<String> nietGevraagd;
    setUp(() {
      map = Directory.systemTemp.createTempSync('geen_studio_kiezen_');
      d = DownloadManager(OnlineService(AppSettings()), SoulseekService(AppSettings()), map.path, () async {})
        ..twijfel = Twijfellijst('${map.path}/twijfel.json')
        ..geenStudio = GeenStudioGeheugen(null);
      tidal = StudioOpTidal.onbekend;
      DownloadManager.studioOpTidalVraag = (artiest, titel, sec) async => tidal;
      nietGevraagd = [];
      DownloadManager.prullenbak = (paden) async {
        for (final p in paden) {
          File(p).deleteSync();
        }
        return paden.toSet();
      };
    });
    tearDown(() {
      versies.wis();
      DownloadManager.studioOpTidalVraag = null;
      DownloadManager.prullenbak = (_) async => {};
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('DE KERN: een studio die TIDAL alleen als cd heeft, wordt niet voorgelegd; de jacht en het geheugen onthouden hem',
        () async {
      final eigen = _flac('${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac', som: 1);
      tidal = StudioOpTidal.alleenCd;
      final studio = _flac('${map.path}/_keuring/a/88 Burning Heart.flac', som: 3, bps: 24);
      expect(
          await d.bewaarAlsTwijfel(studio, eigen.path, .84, 'Soulseek GeneralFLACington', _burning,
              nietGevraagd: () => nietGevraagd.add('GeneralFLACington')),
          isTrue);
      expect(d.twijfel!.van(eigen.path), isNull, reason: 'niet voorgelegd');
      expect(studio.existsSync(), isFalse, reason: 'weg uit de keuringsmap');
      expect(nietGevraagd, ['GeneralFLACington'], reason: 'de blijvende jacht haalt deze kopie niet opnieuw');
      expect(d.geenStudioOfficieel(eigen.path), isTrue, reason: 'en geen andere studio meer voor dit nummer');
      // Een andere uploader met dezelfde rip (zelfde geluid, andere grootte): ook als TIDAL even niet antwoordt.
      tidal = StudioOpTidal.geenAntwoord;
      final zelfde = _flac('${map.path}/_keuring/b/03 Burning Heart.flac', som: 3, bps: 24, extra: 40);
      expect(await d.bewaarAlsTwijfel(zelfde, eigen.path, .85, 'Soulseek manekineko-nas', _burning), isTrue);
      expect(d.twijfel!.van(eigen.path), isNull, reason: 'het geluid is onthouden');
    });

    test('TIDAL heeft hi-res, of weet het niet: gewoon voorgelegd; een vinylrip altijd (de regel geldt alleen studio)',
        () async {
      final eigen = _flac('${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac', som: 1);
      tidal = StudioOpTidal.hires;
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/a/03.flac', som: 3, bps: 24), eigen.path, .84, 'S a', _burning);
      expect(d.twijfel!.van(eigen.path), isNotNull);
      await d.gooiTwijfelWeg(eigen.path);
      tidal = StudioOpTidal.onbekend;
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/b/03.flac', som: 4, bps: 24, extra: 10), eigen.path, .84, 'S b', _burning);
      expect(d.twijfel!.van(eigen.path), isNotNull, reason: 'niets weten is geen bewijs');
      expect(d.geenStudioOfficieel(eigen.path), isFalse);
      await d.gooiTwijfelWeg(eigen.path);
      tidal = StudioOpTidal.alleenCd;
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/c/03.flac', som: 5, bps: 24, extra: 20), eigen.path, .84, 'S c', _burning,
          bronpad: r'music\Survivor\Greatest Hits (Vinyl LP 1989) 24-96\03.flac');
      expect(d.twijfel!.van(eigen.path), isNotNull, reason: 'een vinylrip mag');
    });

    test('Bewaren van een studio die al wachtte (van vóór deze regel): geweigerd zoals Weg…, maar het is geen keuze',
        () async {
      final eigen = _flac('${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac', som: 1);
      final studio = _flac('${map.path}/_keuring/a/88 Burning Heart.flac', som: 3, bps: 24);
      final grootte = studio.lengthSync();
      await d.bewaarAlsTwijfel(studio, eigen.path, .84, 'Soulseek GeneralFLACington', _burning);
      final kandidaat = d.twijfel!.van(eigen.path)!.kandidaat;
      final geluid = d.twijfel!.van(eigen.path)!.md5!;
      tidal = StudioOpTidal.alleenCd;
      final zin = await d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      expect(zin, startsWith('Niet bewaard: TIDAL heeft deze opname alleen in cd-kwaliteit'));
      expect(versies.versiesVan(eigen.path), isEmpty, reason: 'geen studioversie die de nakijker straks weggooit');
      expect(d.twijfel!.van(eigen.path), isNull);
      expect(File(kandidaat).existsSync(), isFalse, reason: 'naar de prullenbak');
      expect(d.twijfel!.afgewezen(eigen.path, grootte), isTrue, reason: 'dezelfde kopie komt niet terug');
      expect(d.twijfel!.afgewezenGeluid('Survivor', _burning.title, geluid), isTrue, reason: 'ook niet van een andere uploader');
      expect(d.twijfel!.gekozen('Survivor', _burning.title), isFalse, reason: 'een vinylrip mag daarna nog gevraagd worden');
      expect(d.geenStudioOfficieel(eigen.path), isTrue);
      expect(eigen.existsSync(), isTrue, reason: 'je eigen kopie blijft');
      // Vervangen (je nummer wordt de studio) net zo.
      tidal = StudioOpTidal.onbekend;
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/b/03.flac', som: 6, bps: 24, extra: 10), eigen.path, .84, 'S b', _burning);
      tidal = StudioOpTidal.alleenCd;
      expect(await d.vervangDoorTwijfel(eigen.path), startsWith('Niet bewaard: TIDAL'));
      expect(eigen.readAsBytesSync()[30], 1, reason: 'je eigen kopie is niet vervangen');
    });

    test('een cd- of vinylkopie bewaren vraagt TIDAL niets', () async {
      final eigen = _flac('${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac', som: 1);
      tidal = StudioOpTidal.onbekend;
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/a/03.flac', som: 3, bps: 24), eigen.path, .84, 'S a', _burning,
          bronpad: r'music\Survivor (Vinyl LP 1989) 24-96\03.flac');
      var gevraagd = 0;
      DownloadManager.studioOpTidalVraag = (a, t, s) async {
        gevraagd++;
        return StudioOpTidal.alleenCd;
      };
      final zin = await d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      expect(zin, isNot(startsWith('Niet bewaard: TIDAL')));
      expect(gevraagd, 0);
    });

    test('DE KERN: twee keer Bewaren terwijl de eerste nog bezig is → één versie; daarna kan het weer', () async {
      final eigen = _flac('${map.path}/Limp Bizkit/Chocolate Starfish/03 - My Generation.flac', som: 1);
      const tags = TrackTags(title: 'My Generation', artist: 'Limp Bizkit', album: 'Chocolate Starfish', trackNo: 3);
      await d.bewaarAlsTwijfel(_flac('${map.path}/_keuring/a/03.flac', som: 3, bps: 24), eigen.path, .86, 'Soulseek leeroy8689', tags);
      final eerste = d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      final tweede = d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      final weg = d.gooiTwijfelWeg(eigen.path);
      final r = await Future.wait([eerste, tweede, weg]);
      expect(r[1], kTwijfelAlBezig);
      expect(r[2], kTwijfelAlBezig, reason: 'ook Weg… niet terwijl hij bewaard wordt');
      expect(r[0], startsWith('Bewaard'));
      expect(versies.versiesVan(eigen.path).length, 1, reason: 'geen "My Generation (2)"');
      expect(await d.gooiTwijfelWeg(eigen.path), 'Er wacht geen twijfelkopie meer voor dit nummer',
          reason: 'het slot is weer open');
    });

    // Saber, 05-12-2026, "Where Is The Love?" (Klaar om te kiezen, cd klaar): Bewaren (cd) gaf altijd "Even geduld — de
    // app is al bezig met deze kopie", en de cd-jacht kon hem om de tien minuten ook niet houden. Een cd van dezelfde
    // soort en persing als je nummer is "gewoon" (één per soort: bewaren is vervangen), en dat vervangen liep opnieuw door
    // het slot dat de keuze zelf al hield. Het geval staat er zoals de cd-jacht het zet (soort cd, niet via de poort).
    test('DE KERN: een cd bewaren die "gewoon" is (bewaren is dan vervangen) weigert zichzelf niet', () async {
      final eigen = _flac('${map.path}/The Black Eyed Peas/Elephunk/13 - Where Is The Love.flac', som: 1);
      const tags =
          TrackTags(title: 'Where Is The Love?', artist: 'The Black Eyed Peas', album: 'Elephunk', trackNo: 13);
      final cd = _flac('${map.path}/_twijfel/05 Where Is the Love.flac', som: 3, extra: 10);
      d.twijfel!.zet(Twijfelgeval(
        id: 'wil',
        pad: eigen.path,
        kandidaat: cd.path,
        bron: 'Soulseek Siraly1978',
        score: .93,
        kwaliteit: 'FLAC 16/44,1',
        ms: 0,
        grootte: cd.lengthSync(),
        gezag: tags.toJson(),
        soort: Kopiesoort.cd,
        vanzelf: true,
      ));
      expect(d.twijfel!.van(eigen.path), isNotNull, reason: 'de cd wacht om te kiezen');
      final zin = await d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      expect(zin, isNot(kTwijfelAlBezig), reason: 'de keuze zelf houdt het slot: het vervangen mag er niet opnieuw door');
      expect(zin, startsWith('Gehouden: cd'), reason: 'de cd ligt nu waar je nummer lag; het vorige staat in _dubbel');
      expect(d.twijfel!.van(eigen.path), isNull, reason: 'gekozen: het geval is voorbij');
      expect(await d.gooiTwijfelWeg(eigen.path), 'Er wacht geen twijfelkopie meer voor dit nummer',
          reason: 'en het slot is weer open');
    });

    // Bij een kopie die "gewoon" blijkt, liep vroeger de hele keuze nog eens: TIDAL opnieuw gevraagd. Een tweede antwoord
    // dat anders uitvalt ("alleen cd" na "hi-res"), gooide de gekozen studio dan alsnog weg. Eén keer vragen is genoeg.
    test('een studio bewaren die "gewoon" is: TIDAL één keer gevraagd, niet nog eens bij het vervangen', () async {
      final eigen = _flac('${map.path}/Survivor/Greatest Hits/03 - Burning Heart.flac', som: 1, bps: 24);
      final studio = _flac('${map.path}/_twijfel/03 Burning Heart.flac', som: 3, bps: 24, extra: 10);
      zetSoort(eigen.path, Kopiesoort.studio);
      addTearDown(() => zetSoort(eigen.path, null));
      d.twijfel!.zet(Twijfelgeval(
        id: 'bh',
        pad: eigen.path,
        kandidaat: studio.path,
        bron: 'Soulseek a',
        score: .9,
        kwaliteit: 'FLAC 24/44,1',
        ms: 0,
        grootte: studio.lengthSync(),
        gezag: _burning.toJson(),
        soort: Kopiesoort.studio,
      ));
      var gevraagd = 0;
      DownloadManager.studioOpTidalVraag =
          (a, t, s) async => gevraagd++ == 0 ? StudioOpTidal.hires : StudioOpTidal.alleenCd;
      final zin = await d.vervangDoorTwijfel(eigen.path, alsVersie: true);
      expect(zin, startsWith('Gehouden: studio'), reason: 'bewaren is hier vervangen');
      expect(gevraagd, 1, reason: 'het tweede antwoord ("alleen cd") had de gekozen studio weggegooid');
    });

    test('ook op het toestel: één keuze tegelijk op de kaart, en de pc koppelt het geheugen', () {
      final m = _bron('lib/main.dart');
      expect(m, contains('final Set<String> _twijfelKeuzeBezig = {};'));
      expect(
          m,
          contains('  Future<void> kies(String actie) async {\n'
              '    if (!_twijfelKeuzeBezig.add(t.path)) return toon(kTwijfelAlBezig);\n'
              '    try {\n      await kiesNu(actie);\n    } finally {\n      _twijfelKeuzeBezig.remove(t.path);\n    }\n  }\n'));
      expect(m, contains("GeenStudioGeheugen('\$appDir\${Platform.pathSeparator}geen_studio.json')"));
      expect(m, contains('      downloads.geenStudio = geenStudio;\n'));
      // Ook de oordelen van de nakijker (sinds 01-12-2026, strenge scan: de jacht haalde weggegooide studio's terug).
      expect(m, contains('      downloads.tidalAlleenCd =\n'
          '          (pad) => tidalBeterGeheugen.hoogsteVan(pad) == TidalKwaliteit.cd || studioNakijker.alleenCdVoor(pad);\n'));
      expect(m, contains('          if ((versie?.sampleRate ?? 0) > 48000 && !(o?.streng ?? false)) return false;\n'
          '          downloads.onthoudGeenStudio(s.anker);\n'));
    });
  });
}
