// Saber, 01-12-2026, op de pc bij Drake — Take Care: *"bij lp geen minuten allemaal nullen ?? en andere geen tracklijst,
// kan toch niet?"*. Twee fouten op de albumpagina:
//  - de LP-tegel (Discogs-master 394138) las een Indonesische cd zonder één lengte, terwijl de hoofdpersing (Canada,
//    3637391) alle zeventien tijden heeft — en Deezer kent ze ook;
//  - de tegel in de discografie kende MusicBrainz én Discogs, opende alleen via MusicBrainz, en dat gaf geen antwoord.

import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/discography.dart';
import 'package:debridmusic/lengtes_aanvullen.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

CatalogTrack _t(int i, String titel, [int sec = 0]) => CatalogTrack(-i, titel, 'Drake', sec, i);

// De tracklijst van de Indonesische cd zoals Discogs hem geeft (32402409): titels, geen enkele lengte.
const _discogs = [
  'Over My Dead Body', 'Shot For Me', 'Headlines', 'Crew Love', 'Take Care', //
  'Marvins Room / Buried Alive (Interlude)', 'Under Ground Kings', "We'll Be Fine", 'Make Me Proud', 'Lord Knows',
  'Cameras / Good Ones Go (Interlude)', 'Doing It Wrong', 'The Real Her', "Look What You've Done",
  'HYFR (Hell Ya Fucking Right)', 'Practice', 'The Ride',
];

// Take Care (Deluxe) zoals Deezer hem geeft (album 1622724, opgevraagd op 01-12-2026): een andere schrijfwijze,
// "Marvins Room" en "Buried Alive Interlude" als twee nummers, en "The Motto" erachter.
final _deezer = [
  _t(1, 'Over My Dead Body', 273), _t(2, 'Shot For Me', 225), _t(3, 'Headlines (Explicit Version)', 236),
  _t(4, 'Crew Love', 209), _t(5, 'Take Care', 277), _t(6, 'Marvins Room', 347),
  _t(7, 'Buried Alive Interlude', 148), _t(8, 'Under Ground Kings', 212), _t(9, "We'll Be Fine", 248),
  _t(10, 'Make Me Proud', 220), _t(11, 'Lord Knows', 308), _t(12, 'Cameras / Good Ones Go Interlude (Medley)', 434),
  _t(13, 'Doing It Wrong', 265), _t(14, 'The Real Her', 321), _t(15, "Look What You've Done", 302),
  _t(16, 'HYFR (Hell Ya Fucking Right)', 206), _t(17, 'Practice', 238), _t(18, 'The Ride', 351),
  _t(19, 'The Motto', 181),
];

// Een catalogus die gasten in de titel zet en andere aanhalingstekens gebruikt, met een remix erachter.
final _deluxe = [
  _t(1, 'Crew Love (feat. The Weeknd)', 209), _t(2, 'Take Care (feat. Rihanna)', 277),
  _t(3, 'We’ll Be Fine (feat. Birdman)', 247), _t(4, 'The Motto (feat. Lil Wayne)', 181),
  _t(5, 'The Motto (Remix)', 254), _t(6, 'The Ride', 351), _t(7, 'Practice', 238), _t(8, 'Headlines', 236),
];

void main() {
  group('lengtesAanvullen', () {
    test('Take Care: alle zeventien lengtes uit Deezer', () {
      final leeg = [for (var i = 0; i < _discogs.length; i++) _t(i + 1, _discogs[i])];
      final uit = lengtesAanvullen(leeg, _deezer);
      expect([for (final t in uit) t.durationSec], [
        273, 225, 236, 209, 277,
        347 + 148, // "Marvins Room / Buried Alive (Interlude)": de twee nummers samen
        212, 248, 220, 308,
        434, // "Cameras / Good Ones Go (Interlude)": op plaats, tussen Lord Knows en Doing It Wrong
        265, 321, 302, 206, 238, 351,
      ]);
      // De titels, ids en plaatsen blijven die van de persing.
      expect([for (final t in uit) t.title], _discogs);
      expect([for (final t in uit) t.position], [for (var i = 1; i <= 17; i++) i]);
      expect(uit.first.id, -1);
    });

    test('gasten, aanhalingstekens en een neutrale staart tellen niet', () {
      final uit = lengtesAanvullen(
          [_t(1, 'Crew Love'), _t(2, 'Take Care'), _t(3, "We'll Be Fine"), _t(4, 'Headlines (Explicit)')], _deluxe);
      expect([for (final t in uit) t.durationSec], [209, 277, 247, 236]);
      expect(lengteSleutel('Headlines - 2011 Remaster'), lengteSleutel('Headlines'));
      expect(lengteSleutel('Headlines (Clean Version)'), lengteSleutel('Headlines'));
      expect(lengteSleutel('Headlines (Radio Edit)'), isNot(lengteSleutel('Headlines')));
      expect(lengteSleutel('Headlines (Single Version)'), isNot(lengteSleutel('Headlines')));
    });

    test('op plaats nooit de lengte van een andere opname', () {
      final bron = [_t(1, 'A', 100), _t(2, 'Take Care (Radio Edit)', 200), _t(3, 'C', 300)];
      final uit = lengtesAanvullen([_t(1, 'A'), _t(2, 'Take Care'), _t(3, 'C')], bron);
      expect([for (final t in uit) t.durationSec], [100, 0, 300]);
      // Draagt het nummer zelf het merk ook, dan mag het wel.
      final live = [_t(1, 'A', 100), _t(2, 'Take Care Live at the O2', 200), _t(3, 'C', 300)];
      final ook = lengtesAanvullen([_t(1, 'A'), _t(2, 'Take Care (Live)'), _t(3, 'C')], live);
      expect([for (final t in ook) t.durationSec], [100, 200, 300]);
    });

    test('op plaats alleen met hetzelfde eerste woord', () {
      final bron = [_t(1, 'A', 100), _t(2, 'Bonus', 200), _t(3, 'C', 300)];
      final uit = lengtesAanvullen([_t(1, 'A'), _t(2, 'Hidden'), _t(3, 'C')], bron);
      expect([for (final t in uit) t.durationSec], [100, 0, 300]);
    });

    test('op plaats alleen als er evenveel tussen ligt', () {
      final bron = [_t(1, 'A', 100), _t(2, 'B one', 200), _t(3, 'B two', 210), _t(4, 'C', 300)];
      final uit = lengtesAanvullen([_t(1, 'A'), _t(2, 'B'), _t(3, 'C')], bron);
      expect([for (final t in uit) t.durationSec], [100, 0, 300]);
      // Twee tegen twee: elk op zijn plaats.
      final twee = lengtesAanvullen([_t(1, 'A'), _t(2, 'B 1'), _t(3, 'B 2'), _t(4, 'C')], bron);
      expect([for (final t in twee) t.durationSec], [100, 200, 210, 300]);
    });

    test('op plaats ook aan het begin en aan het eind', () {
      final bron = [_t(1, 'Intro Skit', 40), _t(2, 'B', 200), _t(3, 'Outro Skit', 50)];
      final uit = lengtesAanvullen([_t(1, 'Intro'), _t(2, 'B'), _t(3, 'Outro')], bron);
      expect([for (final t in uit) t.durationSec], [40, 200, 50]);
      // Een bonusnummer achteraan in de bron: aan het eind ligt er dan meer, en wordt er niet geraden.
      final bonus = [...bron, _t(4, 'Outro Bonus', 99)];
      expect([for (final t in lengtesAanvullen([_t(1, 'Intro'), _t(2, 'B'), _t(3, 'Outro')], bonus)) t.durationSec],
          [40, 200, 0]);
    });

    test('op plaats telt een bron die al bij een ander nummer hoort niet mee', () {
      // De bron zet "Z" vooraan; die hoort bij het laatste nummer, en ligt dus niet in het gat tussen A en C.
      final bron = [_t(1, 'A', 100), _t(2, 'Z', 400), _t(3, 'B x', 200), _t(4, 'C', 300)];
      final uit = lengtesAanvullen([_t(1, 'A'), _t(2, 'B'), _t(3, 'C'), _t(4, 'Z')], bron);
      expect([for (final t in uit) t.durationSec], [100, 200, 300, 400]);
    });

    test('kruisende koppelingen: niet raden', () {
      final bron = [_t(1, 'C', 300), _t(2, 'B x', 200), _t(3, 'A', 100)];
      final uit = lengtesAanvullen([_t(1, 'A'), _t(2, 'B'), _t(3, 'C')], bron);
      expect([for (final t in uit) t.durationSec], [100, 0, 300]);
    });

    test('"A / B" alleen samen als beide delen kloppen', () {
      final bron = [_t(1, 'X', 50), _t(2, 'Marvins Room', 347), _t(3, 'Something Else', 148), _t(4, 'Y', 60)];
      final uit = lengtesAanvullen([_t(1, 'X'), _t(2, 'Marvins Room / Buried Alive'), _t(3, 'Y')], bron);
      expect([for (final t in uit) t.durationSec], [50, 0, 60]);
      // En alleen tegen precies zijn delen: ligt er nog iets tussen, dan is het niet zeker welk stuk erbij hoort.
      final meer = [_t(1, 'X', 50), _t(2, 'Marvins Room', 347), _t(3, 'Buried Alive', 148), _t(4, 'Extra', 9), _t(5, 'Y', 60)];
      final uit2 = lengtesAanvullen([_t(1, 'X'), _t(2, 'Marvins Room / Buried Alive'), _t(3, 'Y')], meer);
      expect([for (final t in uit2) t.durationSec], [50, 0, 60]);
    });

    test('een lengte die er al staat, blijft staan', () {
      final uit = lengtesAanvullen([_t(1, 'Headlines', 240), _t(2, 'Practice')], _deluxe);
      expect([for (final t in uit) t.durationSec], [240, 238]);
    });

    test('niets te doen: dezelfde lijst terug', () {
      final vol = [_t(1, 'Headlines', 240)];
      expect(identical(lengtesAanvullen(vol, _deluxe), vol), isTrue);
      final leeg = [_t(1, 'Headlines')];
      expect(identical(lengtesAanvullen(leeg, const []), leeg), isTrue);
      expect(identical(lengtesAanvullen(leeg, [_t(1, 'Headlines')]), leeg), isTrue, reason: 'een bron zonder lengtes');
    });

    test('een titel die de bron niet kent, blijft zonder lengte', () {
      final uit = lengtesAanvullen([_t(1, 'Hidden Track'), _t(2, 'The Ride')], _deluxe);
      expect([for (final t in uit) t.durationSec], [0, 351]);
      final niets = [_t(1, 'Hidden Track')];
      expect(identical(lengtesAanvullen(niets, _deluxe), niets), isTrue, reason: 'niets gevonden: dezelfde lijst');
    });

    test('een remix is een ander nummer: "The Motto" neemt de lengte van "The Motto (Remix)" niet', () {
      final uit = lengtesAanvullen([_t(1, 'The Motto (Remix)'), _t(2, 'The Motto')], _deluxe);
      expect([for (final t in uit) t.durationSec], [254, 181]);
    });

    test('twee keer dezelfde titel: de lengtes in hun volgorde, ook als de eerste er al een had', () {
      final bron = [_t(1, 'Intro', 60), _t(2, 'Song', 200), _t(3, 'Intro', 90)];
      expect([for (final t in lengtesAanvullen([_t(1, 'Intro'), _t(2, 'Intro')], bron)) t.durationSec], [60, 90]);
      expect([for (final t in lengtesAanvullen([_t(1, 'Intro', 61), _t(2, 'Intro')], bron)) t.durationSec], [61, 90]);
      expect([for (final t in lengtesAanvullen([_t(1, 'Intro'), _t(2, 'Intro'), _t(3, 'Intro')], bron)) t.durationSec],
          [60, 90, 0],
          reason: 'een derde "Intro" krijgt er geen die al gebruikt is');
    });

    test('lengtesOntbreken', () {
      expect(lengtesOntbreken([_t(1, 'A', 1), _t(2, 'B')]), isTrue);
      expect(lengtesOntbreken([_t(1, 'A', 1)]), isFalse);
      expect(lengtesOntbreken(const []), isFalse);
    });
  });

  group('eersteTracklijst', () {
    final lijst = [_t(1, 'Headlines', 236)];

    test('MusicBrainz faalt, Discogs geeft niets, de derde bron wel: die', () async {
      final gevraagd = <String>[];
      final r = await eersteTracklijst<String>(['mb', 'discogs', 'deezer'], (b) async {
        gevraagd.add(b);
        if (b == 'mb') throw const SocketException('HandshakeException');
        if (b == 'discogs') return const <CatalogTrack>[];
        return lijst;
      });
      expect(r, isNotNull);
      expect(r!.$1, 2);
      expect(identical(r.$2, lijst), isTrue);
      expect(gevraagd, ['mb', 'discogs', 'deezer']);
    });

    test('de eerste die iets geeft, beslist: de rest wordt niet gevraagd', () async {
      final gevraagd = <String>[];
      final r = await eersteTracklijst<String>(['mb', 'discogs'], (b) async {
        gevraagd.add(b);
        return lijst;
      });
      expect(r!.$1, 0);
      expect(gevraagd, ['mb']);
    });

    test('null telt als "niets hier"', () async {
      final r = await eersteTracklijst<int>([1, 2], (b) async => b == 1 ? null : lijst);
      expect(r!.$1, 1);
    });

    test('geen enkele bron: null', () async {
      expect(await eersteTracklijst<int>(const [], (_) async => lijst), isNull);
      expect(await eersteTracklijst<int>([1, 2], (_) async => null), isNull);
    });

    test('pagina weg: niet verder vragen', () async {
      var nodig = true;
      final gevraagd = <int>[];
      final r = await eersteTracklijst<int>([1, 2, 3], (b) async {
        gevraagd.add(b);
        nodig = false;
        return null;
      }, nogNodig: () => nodig);
      expect(r, isNull);
      expect(gevraagd, [1]);
    });
  });

  group('de tegel draagt zijn andere bronnen mee', () {
    test('Take Care: open via MusicBrainz, en Discogs als reserve', () {
      final r = DiscoRelease(
        title: 'Take Care',
        kind: RecordKind.album,
        firstDate: '2011-11-14',
        sources: const {DiscoSource.musicbrainz, DiscoSource.discogs},
        refs: {
          DiscoSource.discogs: CatalogRef.discogsMaster(394138),
          DiscoSource.musicbrainz: CatalogRef.musicbrainzGroup('47809021-4515-4215-beea-db3f5dfb6267'),
        },
      );
      final al = r.toCatalogAlbum();
      expect(al.ref.source, CatalogSource.musicbrainzGroup);
      expect([for (final x in al.reserve) '${x.source.name}|${x.id}'], ['discogsMaster|394138']);
    });

    test('alle drie: Deezer opent, dan MusicBrainz, dan Discogs', () {
      final r = DiscoRelease(
        title: 'X',
        kind: RecordKind.album,
        refs: {
          DiscoSource.discogs: CatalogRef.discogsMaster(7),
          DiscoSource.musicbrainz: CatalogRef.musicbrainzGroup('g'),
          DiscoSource.deezer: CatalogRef.deezer(5),
        },
      );
      final al = r.toCatalogAlbum();
      expect(al.ref.source, CatalogSource.deezer);
      expect(al.id, 5);
      expect([for (final x in al.reserve) x.source], [CatalogSource.musicbrainzGroup, CatalogSource.discogsMaster]);
    });

    test('één bron: geen reserve', () {
      final r = DiscoRelease(title: 'X', kind: RecordKind.album, refs: {DiscoSource.discogs: CatalogRef.discogsMaster(7)});
      expect(r.toCatalogAlbum().reserve, isEmpty);
      expect(const CatalogAlbum(1, 'X', null, null, 0, 'album').reserve, isEmpty);
    });
  });

  group('de hoofdpersing van een master gaat voor', () {
    // De acht cd's van master 394138 uit 2011, zoals de versielijst ze gaf (de buffer van de pc, 01-12-2026).
    DiscogsVersion cd(int id, String land, String format) =>
        DiscogsVersion(id, format, 'CD', 'Young Money', 'C$id', land, '2011');
    final versies = [
      cd(32402409, 'Indonesia', 'Album'),
      cd(3637391, 'Canada', 'Album'),
      cd(3285599, 'Europe', 'Album, Deluxe Edition'),
      cd(13335724, 'Australia', 'Album, Deluxe Edition'),
      cd(3370338, 'US', 'Album, Deluxe Edition'),
    ];

    test('zonder de hoofdpersing: de Indonesische (zo ging het mis)', () {
      expect(DiscogsService.orderByPreference(versies).first.id, 32402409);
    });

    test('met de hoofdpersing: Canada, die alle zeventien tijden heeft', () {
      expect(DiscogsService.orderByPreference(versies, main: 3637391).first.id, 3637391);
    });

    test('hoofdPersing leest main_release van het master, en 0 als dat er niet is', () async {
      setAppDirForTest(Directory.systemTemp.createTempSync('dm_hoofdpersing_').path);
      final gevraagd = <String>[];
      final dg = DiscogsService(AppSettings()..discogsToken = 'NEP-TOKEN');
      final (hoofd, leeg, nul) = await http.runWithClient(
          () async => (await dg.hoofdPersing(394138), await dg.hoofdPersing(999), await dg.hoofdPersing(0)),
          () => MockClient((r) async {
                gevraagd.add(r.url.path);
                if (r.url.path == '/masters/394138') {
                  return http.Response(jsonEncode({'id': 394138, 'main_release': 3637391}), 200);
                }
                return http.Response(jsonEncode({'id': 999}), 200);
              }));
      expect(hoofd, 3637391);
      expect(leeg, 0);
      expect(nul, 0);
      expect(gevraagd, ['/masters/394138', '/masters/999'], reason: 'een master 0 wordt niet gevraagd');
    });
  });

  group('vinyl: Deezer heeft geen plaat', () {
    test('schattingen: alleen waar de plaat zelf geen lengte had', () {
      final eigen = [_t(1, 'A', 200), _t(2, 'B'), _t(3, 'C')];
      final cd = [_t(1, 'A', 199), _t(2, 'B', 300), _t(3, 'C')];
      expect(schattingen(eigen, cd), {1: 300});
      expect(schattingen(eigen, eigen), isEmpty);
    });

    test('lengteTekst: echt, ≈ cd, of een streepje — nooit 0:00', () {
      expect(lengteTekst(236), '3:56');
      expect(lengteTekst(236, 240), '3:56', reason: 'een echte lengte gaat voor');
      expect(lengteTekst(0, 495), '≈ 8:15');
      expect(lengteTekst(0), '–');
      expect(lengteTekst(0, 0), '–');
      expect(lengteTekst(65), '1:05');
    });

    test('een medley (Discogs "index") telt als één nummer: Take Care op LP heeft er zeventien', () async {
      setAppDirForTest(Directory.systemTemp.createTempSync('dm_medley_').path);
      Map<String, dynamic> nr(String p, String titel, [String duur = '']) =>
          {'type_': 'track', 'position': p, 'title': titel, 'duration': duur};
      Map<String, dynamic> medley(String titel, List<Map<String, dynamic>> delen) =>
          {'type_': 'index', 'position': '', 'title': titel, 'duration': '', 'sub_tracks': delen};
      // De plaat van 2011 (3294598) zoals Discogs hem geeft; de lengtes van de tweede medley verzonnen, om de som te zien.
      final lp = {
        'id': 3294598,
        'title': 'Take Care',
        'tracklist': [
          nr('A1', 'Over My Dead Body'), nr('A2', 'Shot For Me'), nr('A3', 'Headlines'), nr('A4', 'Crew Love'),
          nr('B1', 'Take Care'),
          medley('Marvins Room / Buried Alive (Interlude)', [nr('B2a', 'Marvins Room'), nr('B2b', 'Buried Alive (Interlude)')]),
          nr('B3', 'Under Ground Kings'), nr('B4', "We'll Be Fine"), nr('C1', 'Make Me Proud'), nr('C2', 'Lord Knows'),
          medley('Cameras / Good Ones Go (Interlude)', [nr('C3a', 'Cameras', '3:40'), nr('C3b', 'Good Ones Go', '3:34')]),
          nr('C4', 'Doing It Wrong'), nr('D1', 'The Real Her'), nr('D2', "Look What You've Done"),
          nr('D3', 'HYFR (Hell Ya Fucking Right)'), nr('D4', 'Practice'), nr('D5', 'The Ride'),
          {'type_': 'heading', 'position': '', 'title': 'Bonus', 'duration': ''},
        ],
      };
      final dg = DiscogsService(AppSettings()..discogsToken = 'NEP-TOKEN');
      final e = await http.runWithClient(() => dg.release(3294598),
          () => MockClient((r) async => http.Response(jsonEncode(lp), 200)));
      expect(e, isNotNull);
      expect(e!.tracklist, hasLength(17), reason: 'twee medleys erbij, de kop "Bonus" niet');
      final marvins = e.tracklist[5], cameras = e.tracklist[10];
      expect(marvins.title, 'Marvins Room / Buried Alive (Interlude)');
      expect(marvins.position, 'B2');
      expect(marvins.seconds, isNull, reason: 'geen van de delen heeft een lengte');
      expect(cameras.position, 'C3');
      expect(cameras.seconds, 220 + 214, reason: 'de delen samen');
    });

    test('een medley met een eigen lengte houdt die, en één deel zonder lengte maakt de som leeg', () async {
      setAppDirForTest(Directory.systemTemp.createTempSync('dm_medley2_').path);
      final plaat = {
        'id': 7,
        'title': 'X',
        'tracklist': [
          {'type_': 'index', 'position': '', 'title': 'Eigen', 'duration': '5:00', 'sub_tracks': [
            {'type_': 'track', 'position': '1a', 'title': 'a', 'duration': '1:00'},
          ]},
          {'type_': 'index', 'position': '', 'title': 'Half', 'duration': '', 'sub_tracks': [
            {'type_': 'track', 'position': '2a', 'title': 'a', 'duration': '1:00'},
            {'type_': 'track', 'position': '2b', 'title': 'b', 'duration': ''},
          ]},
          {'type_': 'index', 'position': '', 'title': 'Leeg', 'duration': ''},
        ],
      };
      final dg = DiscogsService(AppSettings()..discogsToken = 'NEP-TOKEN');
      final e = await http.runWithClient(
          () => dg.release(7), () => MockClient((r) async => http.Response(jsonEncode(plaat), 200)));
      expect([for (final t in e!.tracklist) t.seconds], [300, null, null]);
      expect([for (final t in e.tracklist) t.position], ['1', '2', '']);
    });
  });

  group('de bedrading op de albumpagina', () {
    final bron = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final begin = bron.indexOf('class _AlbumBrowsePageState');
    final pagina = bron.substring(begin, bron.indexOf('\nclass ', begin + 10));
    String stuk(String van) => pagina.substring(pagina.indexOf(van), pagina.indexOf('\n  }\n', pagina.indexOf(van)));

    test('de bron en daarna zijn reserves', () {
      final laad = stuk('Future<void> _load() async {');
      expect(laad, contains('final bronnen = [widget.album.ref, ...widget.album.reserve];'));
      expect(laad, contains('eersteTracklijst<CatalogRef>(bronnen, _tracklijstVan'));
    });

    test('een master begint bij zijn hoofdpersing, en een vinylpagina vraagt alleen platen', () {
      final m = stuk('Future<List<CatalogTrack>?> _loadDiscogsMaster(');
      expect(m, contains('final hoofd = await dg.hoofdPersing(masterId);'));
      expect(m, contains("await dg.versionsOf(masterId, format: vinyl ? 'Vinyl' : null), main: hoofd)"));
      expect(m, contains('final vinyl = widget.album.vinyl;'));
      // Wat de eerste plaat mist, van een andere plaat; een cd-pagina stopt bij de eerste.
      expect(m, contains('if (!vinyl || !lengtesOntbreken(l)) break;'));
      expect(m, contains('lijst = lengtesAanvullen(lijst, l);'));
      expect(m, contains('_persing = v.id;'));
    });

    test('de tegel uit "Vinyl & LP" is een vinyltegel', () {
      final kaart = bron.substring(bron.indexOf('Widget _vinylKaart('), bron.indexOf('Widget _discoCard('));
      expect(kaart, contains('vinyl: true'));
    });

    test('vinyl: ≈ cd-lengtes van Discogs, nooit Deezer, en nooit in de nummers zelf', () {
      final laad = stuk('Future<void> _load() async {');
      final vinyl = laad.indexOf('} else if (widget.album.vinyl) {');
      expect(vinyl, greaterThan(0));
      expect(laad.indexOf('await _schatLengtesUitCd();'), greaterThan(vinyl));
      expect(laad.indexOf('await _vulLengtesAan();'), greaterThan(laad.indexOf('await _schatLengtesUitCd();')),
          reason: 'Deezer pas in de else, na de vinyltak');
      final schat = stuk('Future<void> _schatLengtesUitCd() async {');
      expect(schat, contains("versionsOf(master, format: 'CD'), main: hoofd)"));
      expect(schat, isNot(contains('_catalog')), reason: 'geen Deezer');
      expect(schat, isNot(contains('_tracks =')), reason: 'de downloadzeef mag de ≈-lengte niet zien');
      expect(schat, contains('setState(() => _geschat = geschat);'));
      expect(schat, contains('!identical(lijst, _tracks)'));
      expect(pagina, contains('Text(lengteTekst(t.durationSec, _geschat[i]),'));
      expect(pagina, contains('pinned: widget.album.vinyl ? _persing : null,'));
    });

    test('een losse persing (vinylsingle zonder master) onthoudt welke het was', () {
      expect(pagina, contains('if (l != null && l.isNotEmpty) _persing = ref.intId;'));
    });

    test('lengtes aanvullen alleen bij een bron die niet Deezer is, en Deezer krijgt de officiële tracklijst', () {
      final laad = stuk('Future<void> _load() async {');
      final deezer = laad.indexOf('if (bronnen[plaats].source == CatalogSource.deezer) {');
      expect(deezer, greaterThan(0));
      expect(laad.indexOf('await _preferOfficialTracklist();'), greaterThan(deezer));
      expect(laad.indexOf('await _vulLengtesAan();'), greaterThan(laad.indexOf('} else {', deezer)));
    });

    test('lengtes uit Deezer alleen bij dezelfde opname, in beide richtingen', () {
      final vul = stuk('Future<void> _vulLengtesAan() async {');
      expect(vul, contains('DiscogsService.zelfdeOpname(widget.album.title, hit.album.title)'));
      expect(vul, contains('DiscogsService.zelfdeOpname(hit.album.title, widget.album.title)'));
      expect(vul, contains('lengtesAanvullen(lijst, bron)'));
      expect(vul, contains('!identical(lijst, _tracks)'));
    });

    test('geen antwoord staat er anders dan geen tracklijst', () {
      expect(pagina, contains('_geenAntwoord\n'));
      expect(pagina, contains("'Geen tracklijst: MusicBrainz of Discogs gaf geen antwoord. Probeer het straks opnieuw.'"));
      final laad = stuk('Future<void> _load() async {');
      expect(laad, contains('final fouten = MusicBrainzService.transportErrors + DiscogsService.transportErrors;'));
      expect(laad, contains('final stil = MusicBrainzService.transportErrors + DiscogsService.transportErrors > fouten;'));
      expect(laad, contains('_geenAntwoord = stil;'));
    });

    test('een plaat uit Deezer zoekt Soulseek na de lus, ook als Deezer niets gaf; een andere al in initState', () {
      final laad = stuk('Future<void> _load() async {');
      final zoek = laad.indexOf(
          'if (mounted && widget.album.ref.source == CatalogSource.deezer) unawaited(_preloadSoulseek());');
      expect(zoek, greaterThan(laad.indexOf('await eersteTracklijst')));
      expect(zoek, lessThan(laad.indexOf('if (r == null) {')), reason: 'vóór de lege-pagina-uitgang');
    });
  });
}
