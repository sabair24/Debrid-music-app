// "Geen plaat" (Saber, 01-12-2026, bij Janet Jackson — "Control": drie vinyls die geen plaat waren). Zijn keuze:
// *"B, c en d"*:
//  b. een bestand met de sporen van een TIDAL-download is nooit vinyl;
//  c. de terugregel ("een vinyl die precies even snel draait als je cd en net zo stil wordt, is digitaal") ook tegen je
//     studio, niet alleen tegen je cd;
//  d. Nasty en When I Think of You per bestand rechtzetten als cd, met voorrang op de TIDAL-cd ("een echte vinyl of cd
//     rip is nog altijd anders dan tidal").
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/soort_rechtzetting.dart';
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vinyl.dart';
import 'package:debridmusic/vinylspoor.dart' show stilteVan, uitlijningVan;
import 'package:flutter_test/flutter_test.dart';

/// Een kleine maar echte FLAC: STREAMINFO met [hz], [bits], [sec] seconden en [md5], de tags, en wat "audio".
Uint8List _flac(
    {required int hz, required int bits, int sec = 200, required Map<String, String> tags, List<int>? md5}) {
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
  if (md5 != null) si.setRange(18, 34, md5);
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

const _tags = {'TITLE': 'Nasty', 'ARTIST': 'Janet Jackson', 'ALBUM': 'Control', 'TRACKNUMBER': '2', 'DATE': '1986'};

/// Wat de downloader van TIDAL achterliet in "What Have You Done for Me Lately" (ingekort).
const _tidal = {
  'TIDAL_TRACK_ID': '35716185',
  'TIDAL_DATA': '{ "id": 35716185, "title": "What Have You Done For Me Lately", "audioQuality": "LOSSLESS" }',
};

/// Wat Picard schrijft als het de 12"-plaat koos.
const _picard = {'MEDIA': '12" Vinyl', 'MUSICBRAINZ_ALBUMID': '69e96e0c-cd33-4b79-8f9f-dfbf1cb1794e'};

final _md5a = List<int>.generate(16, (i) => 0xA0 + i);
String get _md5aHex => [for (final b in _md5a) b.toRadixString(16).padLeft(2, '0')].join();

void main() {
  late Directory root;
  late String sep, anker;

  File schrijf(String pad, Uint8List bytes) {
    final f = File(pad);
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(bytes);
    return f;
  }

  String dubbel() => '${root.path}${sep}_dubbel';
  List<File> inDubbel() => Directory(dubbel()).existsSync()
      ? Directory(dubbel()).listSync(recursive: true).whereType<File>().toList()
      : const [];

  /// Een versie van het nummer in [map], met [extra] tags.
  String versie(String map, Kopiesoort soort, String persing,
      {int hz = 96000,
      int bits = 24,
      int sec = 200,
      int sinds = 0,
      Kopiesoort ankerSoort = Kopiesoort.studio,
      Map<String, String> extra = const {},
      List<int>? md5,
      String bron = ''}) {
    final pad = '${root.path}${sep}Albums${sep}Janet Jackson$sep$map${sep}02 - Nasty.flac';
    schrijf(pad, _flac(hz: hz, bits: bits, sec: sec, tags: {..._tags, 'ALBUM': map, ...extra}, md5: md5));
    versies.voegToe(anker, Versie(pad: pad, soort: soort, persing: persing, sindsMs: sinds, bron: bron),
        ankerSoort: ankerSoort);
    zetSoort(pad, soort);
    return pad;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('dm_geen_plaat_');
    sep = Platform.pathSeparator;
    anker = '${root.path}${sep}Albums${sep}Janet Jackson${sep}Control${sep}02 - Nasty.flac';
    schrijf(anker, _flac(hz: 96000, bits: 24, tags: _tags));
    versies.wis();
    resetSoortenVoorToets();
  });
  tearDown(() {
    versies.wis();
    resetSoortenVoorToets();
    stilteVan = null;
    uitlijningVan = null;
    root.deleteSync(recursive: true);
  });

  group('b: sporen van een TIDAL-download', () {
    test('wat telt: het blok van de downloader, een tracknummer, de link naar het nummer — Amazon en Deezer niet', () {
      expect(tidalDownloadUitTags({'tidal_data': '{}'}), isTrue);
      expect(tidalDownloadUitTags({'tidal_track_id': '35716185'}), isTrue);
      expect(tidalDownloadUitTags({'url': 'https://tidal.com/browse/track/169908941'}), isTrue,
          reason: 'zo schrijft tidaler het, ook voor de app zelf');
      expect(tidalDownloadUitTags({'url': 'http://www.tidal.com/track/35716185'}), isTrue);
      expect(tidalDownloadUitTags({'tidal_track_id': '  '}), isFalse, reason: 'leeg is geen spoor');
      expect(tidalDownloadUitTags({'url': 'https://tidal.com/browse/album/35716182'}), isFalse,
          reason: 'een albumlink zegt niets over dit bestand');
      expect(tidalDownloadUitTags({'amazon.com': 'https://www.amazon.co.uk/gp/product/B000091D3P'}), isFalse,
          reason: 'Lionel Richie: een link van SongKong in een echte plaat ("LP rip PCM 24/96")');
      expect(tidalDownloadUitTags({'deezer_track_id': '12345'}), isFalse,
          reason: 'Deezer-nummers bij 24/192: een tagger, Deezer levert geen 24/192');
      expect(tidalDownloadUitTags({'media': '12" Vinyl'}), isFalse);
      expect(tidalDownloadUitTags(const {}), isFalse);
    });

    test('DE KERN: Picard zegt 12"-plaat, de downloader zegt TIDAL: studio in 24 bit, cd in 16 bit', () {
      final hires = schrijf('${root.path}${sep}in${sep}03.flac',
          _flac(hz: 96000, bits: 24, tags: {..._tags, ..._picard, ..._tidal}));
      const bron = r'@@jtkcv\MUSIC\RnB\Contemporary RnB\Janet Jackson\Control - Janet Jackson\03.flac';
      expect(soortVanBestand(hires.path, bron, metMeter: false), Kopiesoort.studio);
      final cd = schrijf('${root.path}${sep}in${sep}02.flac',
          _flac(hz: 44100, bits: 16, tags: {..._tags, 'TIDAL_TRACK_ID': '169908941'}));
      expect(
          soortVanBestand(cd.path, r'music-organized\Janet Jackson\1986 - Control (Album 12 Vinyl) [FLAC 2.0]\02.flac',
              metMeter: false),
          Kopiesoort.cd,
          reason: 'ook als de map vinyl zegt');
    });

    test('zonder TIDAL-sporen blijft het zoals het was: MEDIA=vinyl maakt vinyl (a koos Saber niet)', () {
      final f = schrijf('${root.path}${sep}in${sep}06.flac', _flac(hz: 44100, bits: 16, tags: {..._tags, ..._picard}));
      expect(soortVanBestand(f.path, r'music-organized\Janet Jackson\Control\06.flac', metMeter: false),
          Kopiesoort.vinyl);
    });

    test('bij de start: de TIDAL-"vinyl" telt als studio, verliest van je studio en gaat met die soort naar _dubbel',
        () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      final studio = versie('Control (studio)', Kopiesoort.studio, '', sinds: 1, ankerSoort: Kopiesoort.cd);
      final tidal = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP',
          sec: 201, sinds: 2, ankerSoort: Kopiesoort.cd, extra: {..._picard, ..._tidal});
      final regels = <String>[];
      final r = await eenPerSoort(dubbel: dubbel(), log: regels.add);
      expect(r.tidalVinyl, 1);
      expect([for (final v in versies.versiesVan(anker)) (v.soort, v.pad)], [(Kopiesoort.studio, studio)]);
      expect(File(tidal).existsSync(), isFalse);
      final geparkeerd = inDubbel().single;
      expect(soortVoor(geparkeerd.path)?.soort, Kopiesoort.studio,
          reason: 'met zijn echte soort in _dubbel: de terugzetter zet hem niet terug als vinyl');
      expect(regels.first, contains('van TIDAL gedownload'));
      expect(regels.first, contains('telt als studio'));
    });

    test('het nummer zelf als TIDAL-"vinyl": het wordt cd, in het register en in de groep', () async {
      zetSoort(anker, Kopiesoort.vinyl);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: {..._tags, ..._tidal}));
      versie('Control (studio)', Kopiesoort.studio, '', sinds: 1, ankerSoort: Kopiesoort.vinyl);
      final r = await eenPerSoort(dubbel: dubbel());
      expect(r.tidalVinyl, 1);
      expect(soortVoor(anker)?.soort, Kopiesoort.cd);
      expect(versies.groep(anker)?.soort, Kopiesoort.cd);
      expect(File(anker).existsSync(), isTrue);
    });

    test('zelf vinyl gekozen, of een gewone plaat: blijft vinyl', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      final gekozen = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP',
          sinds: 1, ankerSoort: Kopiesoort.cd, extra: _tidal);
      zetSoort(gekozen, Kopiesoort.vinyl, gekozen: true);
      final r = await eenPerSoort(dubbel: dubbel());
      expect(r.tidalVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
      versies.wis();
      resetSoortenVoorToets();
      zetSoort(anker, Kopiesoort.cd);
      versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986', sinds: 1, ankerSoort: Kopiesoort.cd, extra: _picard);
      expect((await eenPerSoort(dubbel: dubbel())).tidalVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
    });

    test('een TIDAL-"vinyl" met ruis in zijn stilste stuk: het vinylspoor maakt hem niet weer vinyl', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1, ankerSoort: Kopiesoort.cd, extra: _tidal);
      final r = await eenPerSoort(
          dubbel: dubbel(), stilte: (p) async => (stilste: p == anker ? -200.0 : -60.0, seconden: 200.0));
      expect((r.tidalVinyl, r.vinylspoor), (1, 0));
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.studio);
    });

    test('een studio-versie met een vinylmap als bron, maar van TIDAL: blijft studio', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      versie('Control (studio)', Kopiesoort.studio, '',
          sinds: 1,
          ankerSoort: Kopiesoort.cd,
          extra: _tidal,
          bron: r'music\Janet Jackson\1986 - Control (Vinyl Rip 24-96)\02.flac');
      final r = await eenPerSoort(dubbel: dubbel());
      expect(r.bronVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.studio);
    });
  });

  group('c: de terugregel ook tegen je studio', () {
    test('DE KERN: geen cd, een stille studio — de "vinyl" die even snel en even stil is, is je studio', () async {
      zetSoort(anker, Kopiesoort.studio);
      final vinyl = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1);
      final gevraagd = <String>[];
      final regels = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          log: regels.add,
          stilte: (p) async => (stilste: -200.0, seconden: 200.0),
          uitlijning: (ref, p) async {
            gevraagd.add('$ref > $p');
            return (snelheid: 1.0, hoe: 'twee metingen');
          });
      expect(r.nepVinyl, 1);
      expect(gevraagd, ['$anker > $vinyl'], reason: 'tegen je studio gemeten');
      expect(versies.versiesVan(anker), isEmpty, reason: 'als studio verloor hij van het nummer');
      expect(inDubbel(), hasLength(1));
      expect(soortVoor(inDubbel().single.path)?.soort, Kopiesoort.studio);
      expect(regels.first, contains('precies even snel als je studio'));
    });

    test('eerst je cd, dan je studio: een andere master op de cd, maar 0 ppm tegen de studio', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      final studio = versie('Control (studio)', Kopiesoort.studio, '', sinds: 1, ankerSoort: Kopiesoort.cd);
      final vinyl = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 2, ankerSoort: Kopiesoort.cd);
      final gevraagd = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: -200.0, seconden: 200.0),
          uitlijning: (ref, p) async {
            gevraagd.add(ref);
            return (snelheid: ref == studio ? 1.0 : 1.004, hoe: 'twee metingen');
          });
      expect(r.nepVinyl, 1);
      expect(gevraagd, [anker, studio]);
      expect([for (final v in versies.versiesVan(anker)) v.pad], [studio]);
      expect(File(vinyl).existsSync(), isFalse);
    });

    test('een studio die niet stil wordt, is geen bewijs: hij kan zelf een plaat zijn', () async {
      zetSoort(anker, Kopiesoort.studio);
      versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1);
      final gevraagd = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: p == anker ? -58.0 : -200.0, seconden: 200.0),
          uitlijning: (ref, p) async {
            gevraagd.add(ref);
            return (snelheid: 1.0, hoe: 'twee metingen');
          });
      expect(r.nepVinyl, 0);
      expect(gevraagd, isEmpty);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
    });

    test('een plaat met groefruis: de studio wordt niet eens gemeten', () async {
      zetSoort(anker, Kopiesoort.studio);
      final vinyl = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1);
      final gemeten = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async {
            gemeten.add(p);
            return (stilste: p == vinyl ? -61.0 : -200.0, seconden: 200.0);
          },
          uitlijning: (ref, p) async => (snelheid: 1.0, hoe: 'twee metingen'));
      expect(r.nepVinyl, 0);
      expect(gemeten, [vinyl]);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
    });

    test('bij binnenkomst: een "vinyl" die je studio is, wordt studio', () async {
      zetSoort(anker, Kopiesoort.studio);
      final binnen = schrijf('${root.path}${sep}_keuring${sep}t${sep}02.flac',
          _flac(hz: 96000, bits: 24, sec: 201, tags: {'TITLE': 'Nasty', 'ARTIST': 'Janet Jackson'}));
      const bron = r'@@x\Janet Jackson\1986 - Control (Vinyl LP)\02 - Nasty.flac';
      stilteVan = (p) async => (stilste: -200.0, seconden: 200.0);
      final gevraagd = <String>[];
      uitlijningVan = (ref, p) async {
        gevraagd.add(ref);
        return (snelheid: 1.0, hoe: 'twee metingen');
      };
      expect(versieplanVoor(binnen, anker, bron).soort, Kopiesoort.vinyl, reason: 'zijn pad zegt vinyl');
      final regels = <String>[];
      expect(await merkVinylspoor(binnen.path, anker, bron, log: regels.add), isTrue);
      expect(gevraagd, [anker]);
      expect(versieplanVoor(binnen, anker, bron).soort, Kopiesoort.studio);
      expect(regels.single, contains('precies even snel als je studio'));
    });

    test('bij binnenkomst zonder digitale kopie om tegen te meten: niets gemeten, niets veranderd', () async {
      zetSoort(anker, Kopiesoort.vinyl);
      final binnen = schrijf('${root.path}${sep}_keuring${sep}t${sep}02.flac',
          _flac(hz: 96000, bits: 24, sec: 201, tags: {'TITLE': 'Nasty', 'ARTIST': 'Janet Jackson'}));
      final gemeten = <String>[];
      stilteVan = (p) async {
        gemeten.add(p);
        return (stilste: -200.0, seconden: 200.0);
      };
      uitlijningVan = (ref, p) async => (snelheid: 1.0, hoe: 'twee metingen');
      expect(await merkVinylspoor(binnen.path, anker, r'@@x\Control (Vinyl LP)\02.flac'), isFalse);
      // Sinds 04-12-2026 wel zijn eigen stilte: dat is het bewijs dat hij een plaat is (soortBewijs), en versieplanVoor
      // leest die straks zonder te meten. Niets veranderd, en geen andere kopie gemeten.
      expect(gemeten, [binnen.path]);
    });

    test('bij binnenkomst: ook een studio-VERSIE telt, na je cd', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      final studio = versie('Control (studio)', Kopiesoort.studio, '', sinds: 1, ankerSoort: Kopiesoort.cd);
      final binnen = schrijf('${root.path}${sep}_keuring${sep}t${sep}02.flac',
          _flac(hz: 96000, bits: 24, sec: 202, tags: {'TITLE': 'Nasty', 'ARTIST': 'Janet Jackson'}));
      stilteVan = (p) async => (stilste: -200.0, seconden: 200.0);
      final gevraagd = <String>[];
      uitlijningVan = (ref, p) async {
        gevraagd.add(ref);
        return (snelheid: ref == studio ? 1.0 : 1.004, hoe: 'twee metingen');
      };
      expect(await merkVinylspoor(binnen.path, anker, r'@@x\1986 - Control (Vinyl LP)\02.flac'), isTrue);
      expect(gevraagd, [anker, studio]);
    });

    test('de eerste digitale kopie die klopt, beslist: niet verder gemeten, één keer geteld', () async {
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      versie('Control (studio)', Kopiesoort.studio, '', sinds: 1, ankerSoort: Kopiesoort.cd);
      versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', hz: 44100, bits: 16, sec: 201, sinds: 2,
          ankerSoort: Kopiesoort.cd);
      final gevraagd = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: -200.0, seconden: 200.0),
          uitlijning: (ref, p) async {
            gevraagd.add(ref);
            return (snelheid: 1.0, hoe: 'twee metingen');
          });
      expect(r.nepVinyl, 1);
      expect(gevraagd, [anker], reason: 'je cd klopte al');
    });

    test('zelf vinyl gekozen: de terugregel laat hem staan', () async {
      zetSoort(anker, Kopiesoort.studio);
      final v = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1);
      zetSoort(v, Kopiesoort.vinyl, gekozen: true);
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: -200.0, seconden: 200.0),
          uitlijning: (ref, p) async => (snelheid: 1.0, hoe: 'twee metingen'));
      expect(r.nepVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
    });
  });

  group('d: rechtzettingen per bestand', () {
    late String bestand;
    setUp(() => bestand = '${root.path}${sep}soort_rechtzetting.json');

    test('lezen en wissen: alleen geldige soorten; wat toegepast is, gaat eruit; leeg = weg', () async {
      File(bestand).writeAsStringSync(jsonEncode({
        r'D:\Muziek\Control (vinyl)\02 - Nasty.flac': {'s': 'cd', 'md5': 'ABC', 'voorrang': true, 'waarom': 'oude cd'},
        r'D:\Muziek\Control (vinyl)\06 - When I Think of You.flac': {'s': 'cd', 'voorrang': false},
        r'D:\Muziek\x.flac': {'s': 'cassette'},
        r'D:\Muziek\y.flac': 'cd',
      }));
      final r = leesRechtzettingen(bestand);
      expect(r.keys, {rechtzetSleutel(r'D:\Muziek\Control (vinyl)\02 - Nasty.flac'),
          rechtzetSleutel(r'D:\Muziek\Control (vinyl)\06 - When I Think of You.flac')});
      final nasty = r[rechtzetSleutel('d:/muziek/control (vinyl)/02 - nasty.flac')]!;
      expect((nasty.soort, nasty.md5, nasty.voorrang, nasty.waarom), (Kopiesoort.cd, 'abc', true, 'oude cd'));
      final witoy = r.values.firstWhere((x) => x.md5.isEmpty);
      expect((witoy.soort, witoy.voorrang, witoy.waarom), (Kopiesoort.cd, false, ''));
      await wisRechtzettingen(bestand, [r'd:/MUZIEK/Control (vinyl)/02 - Nasty.flac']);
      final rest = jsonDecode(File(bestand).readAsStringSync()) as Map;
      expect(rest.keys, hasLength(3), reason: 'alleen Nasty eruit, de rest onaangeroerd');
      await wisRechtzettingen(bestand, [r'D:\Muziek\Control (vinyl)\06 - When I Think of You.flac', r'D:\Muziek\x.flac',
          r'D:\Muziek\y.flac']);
      expect(File(bestand).existsSync(), isFalse);
      expect(leesRechtzettingen(bestand), isEmpty);
      File(bestand).writeAsStringSync('{kapot');
      expect(leesRechtzettingen(bestand), isEmpty);
    });

    test('DE KERN: de "vinyl" van Control wordt cd, wint met voorrang van de TIDAL-cd, en staat in "(cd)"', () async {
      zetSoort(anker, Kopiesoort.studio);
      final tidalCd = versie('Control (cd)', Kopiesoort.cd, '', hz: 44100, bits: 16, sinds: 1);
      final oud = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986',
          hz: 44100, bits: 16, sec: 201, sinds: 2, extra: _picard, md5: _md5a);
      final gehoord = <String>[];
      final regels = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          log: regels.add,
          rechtzettingen: {
            rechtzetSleutel(oud): (soort: Kopiesoort.cd, md5: _md5aHex, voorrang: true, waarom: 'de cd van 1986'),
          },
          rechtgezet: gehoord.add);
      expect(r.rechtgezet, 1);
      expect(gehoord, [oud]);
      final blijft = versies.versiesVan(anker).single;
      expect(blijft.soort, Kopiesoort.cd);
      expect(blijft.persing, '', reason: 'een cd draagt geen "LP 1986"');
      expect(blijft.pad, tidalCd, reason: 'in de map van zijn soort, op de plek van de TIDAL-cd');
      expect(inDubbel(), hasLength(1), reason: 'de TIDAL-cd in _dubbel, niet gewist');
      expect(soortVoor(blijft.pad), (soort: Kopiesoort.cd, gekozen: true));
      expect(regels.first, contains('is cd — de cd van 1986'));
      expect(r.naarDubbel, 1);
    });

    test('zonder voorrang beslist de keuring zoals altijd: gelijk, dan blijft de oudste (de TIDAL-cd)', () async {
      zetSoort(anker, Kopiesoort.studio);
      final tidalCd = versie('Control (cd)', Kopiesoort.cd, '', hz: 44100, bits: 16, sinds: 1);
      final oud = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986', hz: 44100, bits: 16, sec: 201, sinds: 2);
      await eenPerSoort(
          dubbel: dubbel(),
          rechtzettingen: {rechtzetSleutel(oud): (soort: Kopiesoort.cd, md5: '', voorrang: false, waarom: '')});
      expect(versies.versiesVan(anker).single.pad, tidalCd);
      expect(File(oud).existsSync(), isFalse);
      expect(soortVoor(inDubbel().single.path)?.soort, Kopiesoort.cd);
    });

    test('een ander bestand op dat pad: overgeslagen, en uit de lijst', () async {
      zetSoort(anker, Kopiesoort.studio);
      final oud = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986', hz: 44100, bits: 16, sinds: 2, md5: _md5a);
      final gehoord = <String>[];
      final regels = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          log: regels.add,
          rechtzettingen: {rechtzetSleutel(oud): (soort: Kopiesoort.cd, md5: 'ffff', voorrang: true, waarom: '')},
          rechtgezet: gehoord.add);
      expect(r.rechtgezet, 0);
      expect(gehoord, [oud], reason: 'klopt niet meer: weg uit soort_rechtzetting.json');
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
      expect(regels.single, contains('overgeslagen'));
    });

    test('een rechtzetting gaat voor de regels: rechtgezet als vinyl, met TIDAL-sporen, blijft vinyl', () async {
      zetSoort(anker, Kopiesoort.studio);
      final v = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1, extra: _tidal);
      final r = await eenPerSoort(
          dubbel: dubbel(),
          rechtzettingen: {rechtzetSleutel(v): (soort: Kopiesoort.vinyl, md5: '', voorrang: false, waarom: 'zelf')});
      expect(r.tidalVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
      expect(soortVoor(v)?.gekozen, isTrue);
    });

    test('rechtgezet als vinyl: de terugregel zet hem niet terug; rechtgezet als studio: het vinylspoor ook niet',
        () async {
      zetSoort(anker, Kopiesoort.studio);
      final v = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP', sec: 201, sinds: 1);
      final r = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: -200.0, seconden: 200.0),
          uitlijning: (ref, p) async => (snelheid: 1.0, hoe: 'twee metingen'),
          rechtzettingen: {rechtzetSleutel(v): (soort: Kopiesoort.vinyl, md5: '', voorrang: false, waarom: '')});
      expect(r.nepVinyl, 0);
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.vinyl);
      versies.wis();
      resetSoortenVoorToets();
      zetSoort(anker, Kopiesoort.cd);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: _tags));
      final s = versie('Control (studio)', Kopiesoort.studio, '', sec: 201, sinds: 1, ankerSoort: Kopiesoort.cd);
      final r2 = await eenPerSoort(
          dubbel: dubbel(),
          stilte: (p) async => (stilste: p == anker ? -200.0 : -60.0, seconden: 200.0),
          rechtzettingen: {rechtzetSleutel(s): (soort: Kopiesoort.studio, md5: '', voorrang: false, waarom: '')});
      expect(r2.vinylspoor, 0, reason: 'groefruis, maar jij zei studio');
      expect(versies.versiesVan(anker).single.soort, Kopiesoort.studio);
    });

    test('een rechtzetting houdt stand tegen een tweeling van een andere soort', () async {
      zetSoort(anker, Kopiesoort.studio);
      final oud = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986', hz: 44100, bits: 16, sec: 201, sinds: 2);
      final plaat = versie('Control (vinyl LP 2016)', Kopiesoort.vinyl, 'LP 2016', hz: 44100, bits: 16, sec: 201,
          sinds: 1);
      expect(isTweeling(oud, Kopiesoort.vinyl, plaat, Kopiesoort.vinyl), isTrue, reason: 'even lang, en vinyl');
      await eenPerSoort(
          dubbel: dubbel(),
          rechtzettingen: {rechtzetSleutel(oud): (soort: Kopiesoort.cd, md5: '', voorrang: true, waarom: '')});
      expect({for (final v in versies.versiesVan(anker)) v.soort}, {Kopiesoort.cd, Kopiesoort.vinyl},
          reason: 'de rechtgezette cd blijft cd; de tweeling maakt hem niet weer vinyl');
    });

    test('ook het nummer zelf: rechtgezet als cd, in het register en in de groep', () async {
      zetSoort(anker, Kopiesoort.vinyl);
      schrijf(anker, _flac(hz: 44100, bits: 16, tags: {..._tags, ..._picard}));
      versie('Control (studio)', Kopiesoort.studio, '', sec: 201, sinds: 1, ankerSoort: Kopiesoort.vinyl);
      final r = await eenPerSoort(
          dubbel: dubbel(),
          rechtzettingen: {rechtzetSleutel(anker): (soort: Kopiesoort.cd, md5: '', voorrang: false, waarom: '')});
      expect(r.rechtgezet, 1);
      expect(soortVoor(anker), (soort: Kopiesoort.cd, gekozen: true));
      expect(versies.groep(anker)?.soort, Kopiesoort.cd);
    });

    test('speelt het nummer: dan wacht de rechtzetting op de volgende start', () async {
      zetSoort(anker, Kopiesoort.studio);
      final oud = versie('Control (vinyl)', Kopiesoort.vinyl, 'LP 1986', hz: 44100, bits: 16, sinds: 2);
      final gehoord = <String>[];
      final r = await eenPerSoort(
          dubbel: dubbel(),
          inGebruik: (p) => p == anker,
          rechtzettingen: {rechtzetSleutel(oud): (soort: Kopiesoort.cd, md5: '', voorrang: true, waarom: '')},
          rechtgezet: gehoord.add);
      expect((r.rechtgezet, r.overgeslagen), (0, 1));
      expect(gehoord, isEmpty);
    });
  });
}
