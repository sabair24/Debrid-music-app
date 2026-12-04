// De vinyljacht (Saber, 04-12-2026). Na de nep-studio van Destiny's Child "Emotion" vroeg hij of de app alle bronnen
// bekijkt: "Want als er bewijs is van studio of vinyl, dan moet de app blijven zoeken tot wanneer hij de vinyl of studio
// heeft." En: "Ook als er geen vinyl bestaat bewezen door Discogs of andere bronnen, gewoon niet meer verder zoeken."
// Gevraagd voor welke nummers: "Hele bibliotheek". Een studio die TIDAL in hi-res heeft, haalt de TIDAL-ronde al voor de
// hele bibliotheek (tidal_beter.dart); dit is de vinyl.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/cd_niet_meer.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/paths.dart' show setAppDirForTest;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/soortjacht.dart';
import 'package:debridmusic/tidaler.dart' show Tidaler;
import 'package:debridmusic/twijfel.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vinyl_bestaan.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

/// Discogs zonder net: een artiest met een 7"-single voor elk van [singles], of zonder enige vinyl.
class _Discogs implements VinylBron {
  _Discogs(this.singles);
  final List<String> singles;

  @override
  Future<int?> discogsId(String artiest) async => 1000 + singles.length;

  @override
  Future<({List<Map<String, dynamic>> rijen, bool volledig})?> persingen(int discogsId) async => (
        rijen: [
          for (var i = 0; i < singles.length; i++)
            {
              'id': i + 1,
              'master_id': 50 + i,
              'title': 'X - ${singles[i]}',
              'format': ['Vinyl', '7"', '45 RPM', 'Single'],
              'year': '1991',
            },
        ],
        volledig: true
      );

  @override
  Future<Map<String, dynamic>?> plaat({int? master, int? release}) async => null;

  @override
  Future<int?> uitgaven(int discogsId) async => 100;
}

/// Een kleine maar echte FLAC-kop.
Uint8List _flac({int rate = 44100, int bits = 16, int seconden = 200}) {
  final b = BytesBuilder()..add(ascii.encode('fLaC'));
  b.add([0x80, 0x00, 0x00, 0x22]);
  final si = Uint8List(34);
  final monsters = rate * seconden;
  si[10] = (rate >> 12) & 0xFF;
  si[11] = (rate >> 4) & 0xFF;
  si[12] = ((rate & 0x0F) << 4) | (1 << 1) | (((bits - 1) >> 4) & 0x01);
  si[13] = (((bits - 1) & 0x0F) << 4) | ((monsters >> 32) & 0x0F);
  si[14] = (monsters >> 24) & 0xFF;
  si[15] = (monsters >> 16) & 0xFF;
  si[16] = (monsters >> 8) & 0xFF;
  si[17] = monsters & 0xFF;
  si.setRange(18, 34, List.generate(16, (i) => (rate + bits + i) & 0xFF));
  b.add(si);
  b.add(List.filled(4096, 0x5A));
  return b.toBytes();
}

void main() {
  late Directory root;
  final sep = Platform.pathSeparator;
  late DownloadManager d;
  late List<Track> nummers;
  String pad(String album, String naam) => '${root.path}${sep}Albums${sep}Seal$sep$album$sep$naam';
  String schrijf(String p, {Uint8List? inhoud}) {
    final f = File(p)..parent.createSync(recursive: true);
    if (inhoud == null) {
      f.writeAsStringSync('flac');
    } else {
      f.writeAsBytesSync(inhoud);
    }
    return p;
  }

  Track nummer(String p, String titel, {String artiest = 'Seal', String album = 'Seal'}) =>
      Track(path: p, title: titel, artist: artiest, album: album, duration: const Duration(seconds: 200));

  setUpAll(() async {
    // Seal: "Crazy" en "Killer" als 7"; van de rest weet Discogs het niet (geen tracklijst). Leona Lewis: geen vinyl.
    await vinylBestaan.voor('Seal', _Discogs(['Crazy', 'Killer']));
    await vinylBestaan.voor('Leona Lewis', _Discogs([]));
  });

  setUp(() {
    Tidaler.zetVoorToets(pad: null);
    root = Directory.systemTemp.createTempSync('dm_vj_');
    setAppDirForTest(root.path);
    versies.wis();
    nummers = [];
    d = DownloadManager(OnlineService(AppSettings()), SoulseekService(AppSettings()), root.path, () async {})
      ..twijfel = Twijfellijst('${root.path}${sep}twijfel.json')
      ..soortvragen = Soortvragen('${root.path}${sep}soortvragen.json')
      ..cdjacht = Soortvragen('${root.path}${sep}cdjacht.json', toon: false)
      ..vinyljacht = Soortvragen('${root.path}${sep}vinyljacht.json', toon: false)
      ..cdjachtNummers = (() => nummers)
      ..cdjachtVanaf = DateTime(2000);
  });

  tearDown(() async {
    Tidaler.resetLookup();
    versies.wis();
    await vinylNietMeer.haalWeg(vinylNietMeer.alle.toList());
    await cdNietMeer.haalWeg(cdNietMeer.alle.toList());
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('wat Discogs weet: Crazy op vinyl, Kiss From A Rose niet te zeggen, Leona Lewis geen vinyl', () {
    expect(vinylBestaan.bestaatOpVinyl('Seal', 'Crazy'), isTrue);
    expect(vinylBestaan.bestaatOpVinyl('Seal', 'Kiss From A Rose'), isNull);
    expect(vinylBestaan.bestaatOpVinyl('Leona Lewis', 'Bleeding Love'), isFalse);
  });

  test('DE KERN: elk verliesvrij nummer zonder vinyl krijgt een stille vraag — niet wat zeker niet op vinyl bestaat',
      () async {
    final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
    final kiss = schrijf(pad('Seal II', '02 - Kiss From A Rose.flac'));
    final mp3 = schrijf(pad('Seal', '03 - Killer.mp3'));
    final leona = schrijf('${root.path}${sep}Albums${sep}Leona Lewis${sep}Spirit${sep}01 - Bleeding Love.flac');
    final metVinyl = schrijf(pad('Soul', '01 - A Change Is Gonna Come.flac'));
    final plaat = schrijf(pad('Soul (vinyl)', '01 - A Change Is Gonna Come.flac'));
    versies.voegToe(metVinyl, Versie(pad: plaat, soort: Kopiesoort.vinyl, persing: 'LP', sindsMs: 1),
        ankerSoort: Kopiesoort.cd);
    nummers = [
      nummer(crazy, 'Crazy'),
      nummer(kiss, 'Kiss From A Rose', album: 'Seal II'),
      nummer(mp3, 'Killer'),
      nummer(leona, 'Bleeding Love', artiest: 'Leona Lewis', album: 'Spirit'),
      nummer(metVinyl, 'A Change Is Gonna Come', album: 'Soul'),
    ];
    final r = await d.vinyljachtVegen();
    expect(r.nieuw, 3);
    final v = d.vinyljacht!.van(crazy)!;
    expect(v.soort, Kopiesoort.vinyl);
    expect(v.vanzelf, isTrue);
    expect(v.gezag?['title'], 'Crazy');
    expect(d.vinyljacht!.van(kiss), isNotNull, reason: 'Discogs weet het nog niet: de ronde vraagt het');
    expect(d.vinyljacht!.van(mp3), isNull, reason: 'niet verliesvrij');
    expect(d.vinyljacht!.van(leona), isNull, reason: 'Discogs: geen vinyl — niet zoeken');
    expect(d.vinyljacht!.van(metVinyl), isNotNull,
        reason: 'heeft al een vinyl, maar Discogs zei nog niet dat hij bestaat: de ronde vraagt het na');
    expect(gezochtVoor(crazy), isNull, reason: 'stil: geen "zoekt vinyl" bij duizenden nummers');
    expect(d.cdjacht!.alle, isEmpty, reason: 'een eigen lijst, los van de cd-jacht');
    final terug = Soortvragen('${root.path}${sep}vinyljacht.json', toon: false);
    await terug.laad();
    expect(terug.van(crazy)?.soort, Kopiesoort.vinyl, reason: 'bewaard');
    expect(terug.van(crazy)?.vanzelf, isTrue);
  });

  test('wie intussen een vinyl kreeg, is klaar en telt mee; wie zijn vinylversie weggooide, zoekt niet meer', () async {
    final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
    final killer = schrijf(pad('Seal', '04 - Killer.flac'));
    final weg = schrijf(pad('Seal', '05 - Whirlpool.flac'));
    nummers = [nummer(crazy, 'Crazy'), nummer(killer, 'Killer'), nummer(weg, 'Whirlpool')];
    await d.vinyljachtVegen();
    expect(d.vinyljacht!.alle.length, 3);
    versies.voegToe(crazy, Versie(pad: schrijf(pad('Seal (vinyl)', '01 - Crazy.flac')), soort: Kopiesoort.vinyl),
        ankerSoort: Kopiesoort.cd);
    final killerPlaat = schrijf(pad('Seal (vinyl)', '04 - Killer.flac'));
    versies.voegToe(killer, Versie(pad: killerPlaat, soort: Kopiesoort.vinyl), ankerSoort: Kopiesoort.cd);
    final lib = LibraryStore()..configDirOverride = root.path;
    expect(await lib.removeTracks([killerPlaat], fromDisk: true), 1);
    expect(vinylNietMeer.bevat(killer), isTrue, reason: 'het nummer waar de vinyl bij hoorde');
    expect(cdNietMeer.bevat(killer), isFalse, reason: 'de cd-jacht zoekt gewoon verder');
    File(weg).deleteSync();
    nummers = [nummer(crazy, 'Crazy'), nummer(killer, 'Killer')];
    final r = await d.vinyljachtVegen();
    expect(r.binnen, 1);
    expect(d.vinyljacht!.van(crazy), isNull);
    expect(d.vinyljacht!.binnen, 1);
    expect(d.vinyljacht!.van(killer), isNull, reason: 'je gooide zijn vinyl weg: niet opnieuw zoeken');
    expect(d.vinyljacht!.van(weg), isNull, reason: 'het nummer staat er niet meer');
  });

  test('de ronde: eerst Discogs — nee stopt de vraag, niet te zeggen telt als een ronde, ja zoekt', () async {
    final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
    final kiss = schrijf(pad('Seal II', '02 - Kiss From A Rose.flac'));
    final leona = schrijf('${root.path}${sep}Albums${sep}Leona Lewis${sep}Spirit${sep}01 - Bleeding Love.flac');
    nummers = [nummer(crazy, 'Crazy'), nummer(kiss, 'Kiss From A Rose', album: 'Seal II')];
    d.cdjachtVanaf = DateTime.now().add(const Duration(minutes: 5));
    expect(await d.vinyljachtRonde(), Vinylronde.niets, reason: 'niet vóór het opstarten klaar is');
    expect(d.vinyljacht!.alle, isEmpty);
    d.cdjachtVanaf = DateTime(2000);
    await d.vinyljachtVegen();
    // Een vraag van vóór Discogs het wist (de langst wachtende): die stopt.
    d.vinyljacht!.zet(Soortvraag(
        pad: leona, soort: Kopiesoort.vinyl, artiest: 'Leona Lewis', titel: 'Bleeding Love', sindsMs: 0, vanzelf: true));
    expect(await d.vinyljachtRonde(), Vinylronde.geenVinyl);
    expect(d.vinyljacht!.van(leona), isNull);
    expect(await d.vinyljachtRonde(), Vinylronde.gezocht);
    final v = d.vinyljacht!.van(crazy)!;
    expect(v.rondes, 1, reason: 'niets gevonden (hier geen Soulseek): de vraag blijft, en zoekt later opnieuw');
    expect(v.aanDeBeurt(DateTime.now().add(const Duration(days: 1))), isFalse);
    expect(v.aanDeBeurt(DateTime.now().add(const Duration(days: 2, minutes: 1))), isTrue);
    expect(await d.vinyljachtRonde(), Vinylronde.weetNiet);
    final k = d.vinyljacht!.van(kiss)!;
    expect(k.rondes, 1);
    expect(k.aanDeBeurt(DateTime.now().add(const Duration(days: 2, minutes: 1))), isTrue);
    expect(await d.vinyljachtRonde(), Vinylronde.niets, reason: 'niemand meer aan de beurt');
  });

  test('de ronde: een nummer dat intussen een vinyl kreeg, of waar je zelf vinyl vroeg, zoekt hij niet', () async {
    final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
    final killer = schrijf(pad('Seal', '04 - Killer.flac'));
    nummers = [nummer(crazy, 'Crazy'), nummer(killer, 'Killer')];
    await d.vinyljachtVegen();
    versies.voegToe(crazy, Versie(pad: schrijf(pad('Seal (vinyl)', '01 - Crazy.flac')), soort: Kopiesoort.vinyl),
        ankerSoort: Kopiesoort.cd);
    d.soortvragen!.zet(Soortvraag(pad: killer, soort: Kopiesoort.vinyl, artiest: 'Seal', titel: 'Killer', sindsMs: 1));
    expect(await d.vinyljachtRonde(), Vinylronde.heeftAl);
    expect(d.vinyljacht!.van(crazy), isNull);
    expect(d.vinyljacht!.binnen, 1);
    expect(await d.vinyljachtRonde(), Vinylronde.niets, reason: 'je eigen vraag om vinyl zoekt al');
    expect(d.vinyljacht!.van(killer), isNotNull);
  });

  group('je vinyls nakijken bij Discogs ("De app moet dit controleren")', () {
    late List<String> opgeruimd;
    setUp(() => opgeruimd = []);
    tearDown(() => vinylBronVoorZoeken = null);

    /// Een nummer met een vinylversie ernaast.
    String metVinyl(String artiest, String titel) {
      final p = schrijf('${root.path}${sep}Albums$sep$artiest${sep}Album$sep$titel.flac');
      versies.voegToe(p, Versie(pad: schrijf('${root.path}${sep}Albums$sep$artiest${sep}Album (LP)$sep$titel.flac'),
          soort: Kopiesoort.vinyl, persing: 'LP', sindsMs: 1), ankerSoort: Kopiesoort.cd);
      return p;
    }

    test('DE KERN: weet Discogs het nog niet, dan komt je vinyl vóór het zoeken — en hij blijft tot Discogs beslist',
        () async {
      d.naVinylNee = () async => opgeruimd.add('ruim');
      final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
      final soul = metVinyl('Seal', 'A Change Is Gonna Come');
      nummers = [nummer(crazy, 'Crazy'), nummer(soul, 'A Change Is Gonna Come', album: 'Album')];
      // Het zoeken wacht al langer, maar het nakijken gaat voor.
      d.vinyljacht!.zet(Soortvraag(
          pad: crazy, soort: Kopiesoort.vinyl, artiest: 'Seal', titel: 'Crazy', sindsMs: 0, vanzelf: true));
      await d.vinyljachtVegen();
      expect(await d.vinyljachtRonde(), Vinylronde.weetNiet);
      expect(d.vinyljacht!.van(soul)!.rondes, 1, reason: 'later opnieuw gevraagd');
      expect(d.vinyljacht!.van(crazy)!.rondes, 0, reason: 'nog niet gezocht');
      expect(versies.versiesVan(soul).single.soort, Kopiesoort.vinyl, reason: '"Houden tot Discogs beslist"');
      expect(opgeruimd, isEmpty);
      expect(await d.vinyljachtRonde(), Vinylronde.gezocht, reason: 'daarna pas het zoeken');
    });

    test('zegt Discogs nee over een vinyl die je hebt, dan de opruiming van de start opnieuw — ook zonder Soulseek',
        () async {
      final killer = schrijf(pad('Seal', '04 - Killer.flac'));
      final gala = metVinyl('Gala', 'Freed From Desire');
      nummers = [nummer(killer, 'Killer'), nummer(gala, 'Freed From Desire', artiest: 'Gala', album: 'Album')];
      await d.vinyljachtVegen();
      expect(d.vinyljacht!.van(gala), isNotNull, reason: 'Discogs kent Gala nog niet');
      // Intussen hoort de app van Discogs: Gala heeft geen enkele vinyl.
      await vinylBestaan.voor('Gala', _Discogs([]));
      Vinylronde? tussendoor;
      d.naVinylNee = () async {
        opgeruimd.add('ruim');
        tussendoor = await d.vinyljachtRonde(); // Killer zou anders nu zoeken
      };
      expect(await d.vinyljachtRonde(zoeken: false), Vinylronde.nepVinyl);
      expect(opgeruimd, ['ruim'], reason: 'één keer de opruiming: die zet je cd terug en je "vinyl" naar _dubbel');
      expect(tussendoor, Vinylronde.niets, reason: 'nooit twee rondes tegelijk');
      expect(d.vinyljacht!.van(gala), isNull, reason: 'de vraag is beantwoord');
      expect(await d.vinyljachtRonde(zoeken: false), Vinylronde.niets,
          reason: 'zonder Soulseek zoekt hij niet: Killer wacht');
      expect(d.vinyljacht!.van(killer)!.rondes, 0);
      expect(await d.vinyljachtRonde(), Vinylronde.gezocht, reason: 'met Soulseek wel, en het slot is weer open');
    });

    test('is je vinyl intussen weg, dan zoekt hij zonder Soulseek ook niet', () async {
      final killer = metVinyl('Seal', 'Killer');
      nummers = [nummer(killer, 'Killer', album: 'Album')];
      // Bij het vegen nog een vinyl die Discogs niet kent (geen tracklijst voor deze titel)…
      final s = vinylBestaan.bestaatOpVinyl('Seal', 'Killer');
      expect(s, isTrue, reason: 'Killer bestaat als 7"');
      await d.vinyljachtVegen();
      expect(d.vinyljacht!.van(killer), isNull, reason: 'Discogs kent hem: klaar, geen vraag');
      final soul = metVinyl('Seal', 'Bring It On');
      nummers = [nummer(soul, 'Bring It On', album: 'Album')];
      await d.vinyljachtVegen();
      expect(d.vinyljacht!.van(soul), isNotNull);
      // …en daarna is de vinyl weg (weggegooid, of door de opruiming).
      versies.wis();
      expect(await d.vinyljachtRonde(zoeken: false), Vinylronde.niets);
      expect(d.vinyljacht!.van(soul)!.rondes, 0, reason: 'niet gezocht en niet gevraagd');
    });

    test('een nieuwe veegbeurt begint opnieuw: wie zijn vinyl kwijt is, gaat niet meer voor', () async {
      final crazy = schrijf(pad('Seal', '01 - Crazy.flac'));
      final soul = metVinyl('Seal', 'Bring It On');
      nummers = [nummer(crazy, 'Crazy'), nummer(soul, 'Bring It On', album: 'Album')];
      await d.vinyljachtVegen();
      versies.wis(); // zijn vinyl is weg
      d.vinyljacht!.zet(Soortvraag(
          pad: crazy, soort: Kopiesoort.vinyl, artiest: 'Seal', titel: 'Crazy', sindsMs: 0, vanzelf: true));
      await d.vinyljachtVegen();
      expect(await d.vinyljachtRonde(), Vinylronde.gezocht);
      expect(d.vinyljacht!.van(crazy)!.rondes, 1, reason: 'wie het langst wacht');
      expect(d.vinyljacht!.van(soul)!.rondes, 0);
    });

    test('kent Discogs het nummer na het vragen, dan is je vinyl klaar', () async {
      vinylBronVoorZoeken = () => _Discogs(['Smooth Operator']);
      final sade = metVinyl('Sade', 'Smooth Operator');
      nummers = [nummer(sade, 'Smooth Operator', artiest: 'Sade', album: 'Album')];
      await d.vinyljachtVegen();
      expect(d.vinyljacht!.van(sade), isNotNull);
      expect(await d.vinyljachtRonde(zoeken: false), Vinylronde.heeftAl);
      expect(d.vinyljacht!.van(sade), isNull);
      expect(d.vinyljacht!.binnen, 1);
      expect(versies.versiesVan(sade).single.soort, Kopiesoort.vinyl);
    });
  });

  test('wat hij vindt, blijft meteen als vinylversie naast je nummer — stil, en de vraag is beantwoord', () async {
    final mijn = schrijf(pad('Seal', '01 - Crazy.flac'), inhoud: _flac());
    zetSoort(mijn, Kopiesoort.cd);
    final v = Soortvraag(
        pad: mijn, soort: Kopiesoort.vinyl, artiest: 'Seal', titel: 'Crazy', seconden: 200, sindsMs: 1, vanzelf: true);
    d.vinyljacht!.zet(v);
    final binnen = File('${root.path}${sep}_keuring${sep}a${sep}01 Crazy.flac')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_flac(rate: 96000, bits: 24, seconden: 206));
    expect(await d.zetKlaarVoorToets(v, binnen, 'Soulseek a', r'@@a\Seal (1991) [Vinyl 24-96]\01.flac', .93), isTrue);
    final zin = await d.houdCdMeteenVoorToets(v);
    expect(zin, 'vinyl binnen: Seal — Crazy');
    final vs = versies.versiesVan(mijn);
    expect(vs.single.soort, Kopiesoort.vinyl);
    expect(File(vs.single.pad).existsSync(), isTrue);
    expect(versies.speelVersie(mijn, ankerSoort: Kopiesoort.cd), isNull, reason: 'je cd blijft wat je hoort');
    expect(twijfelVoor(mijn), isNull, reason: 'niets in Kiezen');
    expect(d.vinyljacht!.van(mijn), isNull, reason: 'de vraag is beantwoord');
    expect(d.vinyljacht!.binnen, 1);
  });

  test('dezelfde opname: zeker, of een andere mastering die ongeveer even lang is — met de speling van een plaat', () {
    expect(vinylAlsVersieGoed(0.95), isTrue);
    expect(vinylAlsVersieGoed(0.85, lengte: 212, seconden: 200), isTrue, reason: '12 s langer: een plaat draait langer');
    expect(cdAlsVersieGoed(0.85, lengte: 212, seconden: 200), isFalse, reason: 'een cd mag dat niet');
    expect(vinylAlsVersieGoed(0.85, lengte: 215, seconden: 200), isTrue);
    expect(vinylAlsVersieGoed(0.85, lengte: 216, seconden: 200), isFalse);
    expect(vinylAlsVersieGoed(0.85, lengte: 184, seconden: 200), isFalse);
    expect(vinylAlsVersieGoed(0.85), isFalse, reason: 'zonder lengte alleen de zekere');
    expect(vinylAlsVersieGoed(0.80, lengte: 200, seconden: 200), isTrue);
    expect(vinylAlsVersieGoed(0.79, lengte: 200, seconden: 200), isFalse);
  });

  test('aangesloten: de cd eerst, de keuring houdt alleen een bewezen vinyl, en de lijsten op de pc', () {
    final o = _bron('lib/online.dart');
    expect(o, contains('    if (kanZoeken && await cdjachtRonde()) return;\n    await vinyljachtRonde(zoeken: kanZoeken);'),
        reason: 'je vinyls nakijken bij Discogs kan ook zonder Soulseek');
    final m = _bron('lib/main.dart');
    expect(m, contains('      downloads.naVinylNee = opruimen;\n'
        '      Timer(const Duration(minutes: 3), () => unawaited(opruimen()));\n'),
        reason: 'een zekere nee van Discogs doet de opruiming van de start opnieuw');
    expect(m, contains('        if (opruimenLoopt) {\n          opruimenNogEens = true;\n          return;\n        }\n'),
        reason: 'nooit twee opruimingen tegelijk');
    expect(o, contains('    if (soort == Kopiesoort.vinyl) await vinylNietMeer.haalWeg([for (final t in te) t.path]);'));
    expect(
        o,
        contains('    if (v.vanzelf && soort == Kopiesoort.vinyl) {\n'
            '      final b = soortbewijsVoor(staged.path, Kopiesoort.vinyl, opVinyl: true);\n'
            '      if (b.stand != Bewijsstand.bewezen) return weg('));
    expect(o, contains('final versieGoed = v.soort == Kopiesoort.vinyl ? vinylAlsVersieGoed : cdAlsVersieGoed;'));
    expect(o, contains('        if (!geen.first.vanzelf) {\n          _meldKlaar('), reason: 'de vinyljacht is stil');
    expect(o, contains('          vinyljacht?.herNoem(pad, uit.path);'));
    expect(o, contains('        vinyljacht?.herNoem(pad, uit.pad);'));
    expect(o, contains('g.soort == Kopiesoort.vinyl && g.vanzelf'), reason: 'wat niet meteen kon blijven, later stil');
    expect(m, contains('      downloads.vinyljacht = vinylVragen;'));
    expect(m, contains('  if (mode.owner) await vinylNietMeer.laad();'));
    expect(_bron('lib/library.dart'), contains('      if (vinylWeg.isNotEmpty) await vinylNietMeer.zet(vinylWeg);'));
  });
}
