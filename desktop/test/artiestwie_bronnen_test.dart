// Elke bron moet over dezelfde persoon gaan (lib/artiestwie.dart).
//
// Saber, 20-12-2026, op de artiestpagina van de Franse zangeres Priscilla: de platen van een Braziliaanse, en "Clara Elena
// Moroni" als echte naam. "Ik wil dat zo iets nooit meer verkeerd loopt." Hieronder één nagebootst internet met wat de bronnen
// die dag zeiden, en daar gaan ze allemaal doorheen.
import 'dart:convert';
import 'dart:io';


import 'package:debridmusic/artiestwie.dart';
import 'package:debridmusic/artiestwie_buffers.dart';

import 'package:debridmusic/cachesleutel.dart';
import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/discography_service.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/wikipedia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _frans = 'bfb15dc3-d38f-4837-9aa5-d252502f65ed';
const _braziliaans = '66c2552b-026a-4481-8735-e202a6987644';

/// Wat Deezer, MusicBrainz, Discogs, TheAudioDB en Wikidata zeggen. [mbZwijgt]: MusicBrainz geeft een storing.
MockClient _net({bool mbZwijgt = false, List<String>? gevraagd}) => MockClient((r) async {
      final u = r.url, q = u.queryParameters, pad = u.path;
      gevraagd?.add('${u.host}$pad?${u.query}');
      http.Response j(Object? o) =>
          http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      Map<String, dynamic> dz(int id, String naam, int fans) =>
          {'id': id, 'name': naam, 'nb_fan': fans, 'picture_xl': 'https://foto/$id.jpg'};
      final brazilie = dz(4089983, 'PRISCILLA', 737171), frankrijk = dz(8153, 'Priscilla', 11511);
      switch (u.host) {
        case 'api.deezer.com':
          if (pad == '/search/artist') return j({'data': [brazilie, frankrijk]});
          if (pad == '/search') {
            return j({
              'data': [
                {'id': 1, 'title': "Toujours pas d'amour", 'duration': 200, 'artist': frankrijk, 'album': {'id': 5, 'title': 'x'}},
              ]
            });
          }
          Map<String, dynamic> plaat(int id, String t, String d) =>
              {'id': id, 'title': t, 'release_date': d, 'record_type': 'album', 'nb_tracks': 12};
          if (pad == '/artist/8153/albums') return j({'data': [plaat(11, 'Une Fille Comme Moi', '2004-02-09')], 'total': 1});
          if (pad == '/artist/4089983/albums') return j({'data': [plaat(12, 'ECO', '2026-01-01')], 'total': 1});
          if (pad == '/artist/8153') return j(frankrijk);
          if (pad == '/artist/4089983') return j(brazilie);
        case 'musicbrainz.org':
          if (mbZwijgt) return http.Response('', 500);
          if (pad.endsWith('/url')) {
            if (!'${u.queryParametersAll['resource']}'.contains('8153')) return http.Response('{}', 404);
            return j({
              'resource': 'https://www.deezer.com/artist/8153',
              'relations': [
                {'type': 'free streaming', 'artist': {'id': _frans, 'name': 'Priscilla'}},
              ],
            });
          }
          if (pad.endsWith('/artist')) {
            // De eerste met die naam is de Braziliaanse: zo koos de app vroeger.
            return j({
              'artists': [
                {'id': _braziliaans, 'name': 'PRISCILLA', 'score': 100},
                {'id': _frans, 'name': 'Priscilla', 'score': 99},
              ]
            });
          }
          if (pad.endsWith('/artist/$_frans')) {
            return j({
              'id': _frans,
              'name': 'Priscilla',
              'relations': [
                {'type': 'discogs', 'url': {'resource': 'https://www.discogs.com/artist/448651'}},
                {'type': 'wikidata', 'url': {'resource': 'https://www.wikidata.org/wiki/Q437124'}},
              ],
            });
          }
          if (pad.endsWith('/release-group')) {
            final wie = '${q['artist'] ?? ''}${q['query'] ?? ''}';
            final titel = wie.contains(_frans) ? 'Bric à brac' : 'Você Aprendeu a Amar?';
            return j({
              'release-group-count': 1,
              'count': 1,
              'release-groups': [
                {'id': 'rg-$titel', 'title': titel, 'primary-type': 'Album', 'first-release-date': '2005-01-01'},
              ],
            });
          }
          return http.Response('{}', 404);
        case 'api.discogs.com':
          if (pad == '/database/search') {
            return j({
              'results': [
                {'id': 777, 'title': 'Priscilla', 'type': 'artist'},
              ]
            });
          }
          if (pad == '/artists/448651') return j({'id': 448651, 'name': 'Priscilla (2)', 'realname': 'Préscillia Betti'});
          if (pad == '/artists/777') return j({'id': 777, 'name': 'Priscilla', 'realname': 'Clara Elena Moroni'});
        case 'www.theaudiodb.com':
          Map<String, dynamic> rij(String id, String mb, String genre) => {
                'idArtist': id,
                'strArtist': 'Priscilla',
                'strMusicBrainzID': mb,
                'strGenre': genre,
                'strArtistLogo': 'https://beeld/$id-logo.png',
              };
          if (pad.endsWith('/search.php')) return j({'artists': [rij('900', _braziliaans, 'Gospel')]});
          if (pad.endsWith('/artist-mb.php')) {
            return j({'artists': q['i'] == _frans ? [rij('147307', _frans, 'Franse pop')] : null});
          }
        case 'nl.wikipedia.org' || 'en.wikipedia.org':
          return j({'query': {'search': [], 'pages': []}});
        case 'www.wikidata.org':
          if (q['action'] == 'wbgetentities') {
            return j({
              'entities': {
                q['ids']: {
                  'sitelinks': {
                    'enwiki': {'title': q['ids'] == 'Q437124' ? 'Priscilla Betti' : 'Priscilla Alcantara'},
                  }
                }
              }
            });
          }
          if (q['action'] == 'wbsearchentities') {
            return j({
              'search': [
                {'id': 'Q999', 'label': 'Priscilla', 'description': 'Braziliaans zangeres'},
              ]
            });
          }
          if (q['action'] == 'wbgetclaims') {
            // Ook de Braziliaanse is een artiest, met haar eigen nummer.
            return j({
              'claims': {
                if (q['property'] == 'P434')
                  'P434': [
                    {'mainsnak': {'datavalue': {'value': q['entity'] == 'Q437124' ? _frans : _braziliaans}}},
                  ],
              }
            });
          }
      }
      return http.Response('{}', 404);
    });

/// Een toestel zonder internet naar de bronnen: alleen de pc kan antwoorden.
class _Zwijgt implements WieBronnen {
  @override
  Future<Map<String, dynamic>?> deezer(String pad) async => null;
  @override
  Future<Map<int, List<MbArtist>>?> koppelingen(List<int> ids) async => null;
  @override
  Future<List<MbArtist>?> opNaam(String naam) async => null;
  @override
  Future<WieVerwijzingen?> verwijzingen(String mbid) async => null;
  @override
  Future<List<String>?> platen(String mbid) async => null;
  @override
  Future<String?> vroegerOpNaam(String naam) async => null;
}

void main() {
  late Directory map;
  final settings = AppSettings()..discogsToken = 'toets';
  final sep = Platform.pathSeparator;

  setUp(() {
    map = Directory.systemTemp.createTempSync('wie_bronnen');
    setAppDirForTest(map.path);
    MusicBrainzService.resetLanes();
    MusicBrainzService.busyWacht = (_) async {};
    ArtiestWijzer.vast = ArtiestWijzer(EchteWieBronnen(MusicBrainzService()),
        eigen: (n) => n.toLowerCase() == 'priscilla' ? const [(titel: "Toujours pas d'amour", album: 'Une Fille Comme Moi')] : const [],
        bewaardAnders: CoverEnricher(settings).bewaardBeeldIsAnders,
        vergeetNaam: (n, {required alles}) => vergeetArtiest(appDir, n, alles: alles));
  });
  tearDown(() => ArtiestWijzer.vast = null);

  Future<T> opHetNet<T>(Future<T> Function() f, {bool mbZwijgt = false, List<String>? gevraagd}) =>
      http.runWithClient(f, () => _net(mbZwijgt: mbZwijgt, gevraagd: gevraagd));
  DiscographyService disco() => DiscographyService(CatalogService(), MusicBrainzService(), DiscogsService(settings));

  test('DE KERN: alle bronnen gaan over de Franse Priscilla', () async {
    await opHetNet(() async {
      final dz = await disco().vanDeezer('Priscilla');
      expect([for (final r in dz.releases) r.title], ['Une Fille Comme Moi']);
      final mb = await disco().vanMusicBrainz('Priscilla');
      expect([for (final r in mb.releases) r.title], ['Bric à brac']);

      expect(await disco().discogsIdVoor('Priscilla'), 448651);
      final wie = await DiscogsService(settings).artist('Priscilla', id: 448651);
      expect(wie?.realname, 'Préscillia Betti');

      expect(await CoverEnricher.audioDbGenre('Priscilla'), 'Franse pop');
      expect((await CoverEnricher(settings).deezerFotoAdres('Priscilla'))?.url, contains('8153'));
      final t = await WikipediaService().titelVoor('Priscilla');
      expect(t?.titel, 'Priscilla Betti');
      expect(await WikipediaService().wikidataVoor('Priscilla'), 'Q437124');
      expect((await CatalogService().latestFromArtists(['Priscilla'])).map((h) => h.album.title), isNot(contains('ECO')));
    });
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('DE KERN: zwijgt MusicBrainz, dan staat er niets van een ander', () async {
    await opHetNet(mbZwijgt: true, () async {
      expect((await disco().vanDeezer('Priscilla')).releases.single.title, 'Une Fille Comme Moi');
      final mb = await disco().vanMusicBrainz('Priscilla');
      expect(mb.status, BronStatus.onbereikbaar);
      expect(mb.releases, isEmpty);
      // Hier kwam Clara Elena Moroni vandaan: Discogs zocht dan zelf op de naam.
      await expectLater(disco().discogsIdVoor('Priscilla'), throwsA(isA<HttpException>()));
      expect((await disco().vanDiscogs('Priscilla')).status, BronStatus.onbereikbaar);
      expect(await WikipediaService().titelVoor('Priscilla'), isNull);
      expect(await CoverEnricher(settings).artistArt('Priscilla'), isNull);
    });
    // En dat wordt niet onthouden als "bestaat niet": zodra MusicBrainz er weer is, klopt het.
    for (final f in map.listSync(recursive: true).whereType<File>()) {
      if (f.path.contains('musicbrainz') || f.path.contains('${sep}mb')) f.deleteSync();
    }
    await opHetNet(() async {
      expect(await disco().discogsIdVoor('Priscilla'), 448651);
      // Wikipedia onthoudt een hapering een uur, geen week.
      final wiki = WikipediaService.naamBestandVoor('Priscilla');
      expect(jsonDecode(wiki.readAsStringSync()), isNot(contains('_notfound')));
      wiki.deleteSync();
      expect((await WikipediaService().titelVoor('Priscilla'))?.titel, 'Priscilla Betti');
    });
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('een artikel dat onder haar naam bewaard is maar over een ander gaat, wordt vervangen', () async {
    await opHetNet(() async {
      // Eerst terwijl nog niet vaststaat wie ze is, dan als dat al bekend is.
      for (var i = 0; i < 2; i++) {
        WikipediaService.naamBestandVoor('Priscilla')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(jsonEncode({'taal': 'en', 'titel': 'Priscilla Alcantara', 'q': 'Q999', 'v': 2}));
        expect((await WikipediaService().titelVoor('Priscilla'))?.titel, 'Priscilla Betti', reason: '$i');
      }
    });
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('de Braziliaanse uit Online zoeken houdt haar eigen pagina en haar eigen buffers', () async {
    await opHetNet(() async {
      final naam = await ArtiestWijzer.vast!.sleutelVoor('PRISCILLA', deezerId: 4089983);
      expect(naam, 'PRISCILLA ⟦4089983⟧');
      final dz = await disco().vanDeezer(naam);
      expect([for (final r in dz.releases) r.title], ['ECO']);
      // MusicBrainz kent haar niet als deze Deezer-pagina, en er heten er twee zo: dan geen platen op naam.
      final mb = await disco().vanMusicBrainz(naam);
      expect(mb.status, BronStatus.andereArtiest);
      expect(mb.releases, isEmpty);
      expect(DiscographyService.bestandVoor(naam).path, isNot(DiscographyService.bestandVoor('Priscilla').path));
      expect(WikipediaService.naamBestandVoor(naam).path, isNot(WikipediaService.naamBestandVoor('Priscilla').path));
      expect((await CoverEnricher(settings).deezerFotoAdres(naam))?.url, contains('4089983'));
    });
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('wat vroeger onder haar naam bewaard is, gaat weg; haar discografie van toen komt er niet in', () async {
    final h = fnv1a('priscilla');
    File b(String p) => File('${map.path}$sep$p')..parent.createSync(recursive: true);
    b('artistart$sep$h.json').writeAsStringSync('{}');
    b('bios$sep$h.txt').writeAsStringSync('Priscilla Alcantara is een Braziliaanse…');
    b('artists$sep$h.jpg').writeAsStringSync('foto');
    final oud = DiscographyService.bestandVoor('Priscilla', schema: DiscographyService.vorigSchema)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'fetchedMs': 1, 'releases': []}));
    await opHetNet(() async {
      expect(await disco().lees('Priscilla'), isNull, reason: 'nog niet bekend wie ze is');
      await ArtiestWijzer.vast!.wie('Priscilla');
      expect(await disco().lees('Priscilla'), isNull, reason: 'er heten er meer zo: die lijst kan van een ander zijn');
    });
    expect(oud.existsSync(), isTrue);
    expect(b('bios$sep$h.txt').existsSync(), isFalse);
    expect(b('artists$sep$h.jpg').existsSync(), isFalse);
    expect(b('artistart$sep$h.json').existsSync(), isFalse);
    expect(CoverEnricher.naamgenootGevonden.value, 'Priscilla', reason: 'een open pagina haalt het opnieuw');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('een bewaard beeld van een ander wordt herkend; het hare blijft, en zwijgen is geen oordeel', () async {
    final f = File('${map.path}${sep}artistart$sep${fnv1a('priscilla')}.json')..parent.createSync(recursive: true);
    void bewaard(String logo) => f.writeAsStringSync(jsonEncode(ArtistArt(logo: logo).toJson()));
    final enr = CoverEnricher(settings);
    await opHetNet(() => ArtiestWijzer.vast!.wie('Priscilla'), mbZwijgt: true);
    bewaard('https://beeld/900-logo.png'); // de Braziliaanse, zoals TheAudioDB op naam gaf
    expect(await opHetNet(() => enr.bewaardBeeldIsAnders('Priscilla'), mbZwijgt: true), isNull);
    for (final m in map.listSync(recursive: true).whereType<File>()) {
      if (m.path.contains('musicbrainz') || m.path.contains('${sep}mb')) m.deleteSync();
    }
    expect(await opHetNet(() => enr.bewaardBeeldIsAnders('Priscilla')), isTrue);
    bewaard('https://beeld/147307-logo.png');
    expect(await opHetNet(() => enr.bewaardBeeldIsAnders('Priscilla')), isFalse);
    // Hetzelfde beeld op een ander adres van TheAudioDB (SYML, 20-12-2026).
    bewaard('https://r2.elders.com/images/147307-logo.png');
    expect(await opHetNet(() => enr.bewaardBeeldIsAnders('Priscilla')), isFalse);
    f.deleteSync();
    expect(await opHetNet(() => enr.bewaardBeeldIsAnders('Priscilla')), isFalse);
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('een toestel vraagt het de pc, ook onderweg, en hoeft dan zelf niets uit te zoeken', () async {
    expect(weigerVanBuiten('/api/artiestwie', 'GET'), isNull);
    await opHetNet(() => ArtiestWijzer.vast!.wie('Priscilla'));
    final server = LanServer(
        library: LibraryStore()..configDirOverride = map.path,
        token: 'toets',
        state: LanStateStore(File('${map.path}${sep}state.json')),
        pairing: PairingStore(),
        port: 0,
        version: '1');
    expect(await server.start(), isNull);
    addTearDown(server.dispose);
    final pc = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'toets'));
    final vergeten = <String>[];
    final gsm = ArtiestWijzer(_Zwijgt(),
        vraagPc: (n, id) => pc.artiestWie(n, deezerId: id), vergeetNaam: (n, {required alles}) async => vergeten.add(n));
    final w = await gsm.wie('Priscilla');
    expect((w.deezer, w.mbid), (8153, _frans));
    expect(w.discogs, [448651]);
    expect(await gsm.sleutelVoor('Priscilla', deezerId: 4089983), 'Priscilla ⟦4089983⟧');
    // En één keer bij het begin: van wie er vroeger een ander bewaard werd.
    await gsm.neemOver((await pc.artiestWie(''))!);
    expect(vergeten, ['Priscilla']);
  }, timeout: const Timeout(Duration(seconds: 60)));

  group('TheAudioDB op nummer', () {
    const franse = {'strArtist': 'Priscilla', 'strMusicBrainzID': _frans};
    const andere = {'strArtist': 'Priscilla', 'strMusicBrainzID': _braziliaans};
    Future<Map<String, dynamic>?> kies(ArtiestWie w, Map<String, dynamic>? rij,
            {Map<String, dynamic>? opMb, String? huidig}) =>
        kiesAudioDbVoorWie(w, rij,
            opMb: (_) async => opMb, huidigMb: (m) async => huidig ?? m, opNaam: (r) async => {...r, 'opNaam': true});
    const bekend = ArtiestWie(naam: 'Priscilla', mbid: _frans, naamgenoten: true, mbKlaar: true);

    test('de rij met zijn nummer, en anders die op nummer', () async {
      expect(await kies(bekend, franse), franse);
      expect(await kies(bekend, andere, opMb: franse), franse);
      expect(await kies(bekend, null, opMb: franse), franse);
      expect(await kies(bekend, andere), isNull, reason: 'liever geen foto dan die van een ander');
    });

    test('een nummer dat MusicBrainz intussen samenvoegde, telt', () async {
      expect(await kies(bekend, andere, huidig: _frans), andere);
      // Ook als er op het nummer een andere rij is: die op naam is dezelfde, en heet zoals jij hem kent (The Jacksons).
      expect(await kies(bekend, andere, opMb: franse, huidig: _frans), andere);
    });

    test('zonder nummer: op naam alleen als niemand anders zo heet, en zwijgen is geen nee', () async {
      const alleen = ArtiestWie(naam: 'X', naamgenoten: false, mbKlaar: true);
      const meer = ArtiestWie(naam: 'X', naamgenoten: true, mbKlaar: true);
      const stil = ArtiestWie(naam: 'X', naamgenoten: true, mbKlaar: false);
      expect((await kies(alleen, andere))?['opNaam'], isTrue);
      expect(await kies(meer, andere), isNull);
      await expectLater(kies(stil, andere), throwsA(isA<HttpException>()));
    });
  });

  test('je nummers per artiest: de gast telt niet mee, en nieuwe nummers komen erbij', () {
    var nu = DateTime(2026, 12, 20);
    Track t(String artiest, String titel) => Track(path: '$artiest-$titel', title: titel, artist: artiest, album: 'A');
    final lijst = [t('Priscilla', 'Regarde-moi'), t('Dave feat. Stormzy', 'Clash')];
    final eigen = EigenPerArtiest(() => lijst, nu: () => nu);
    expect(eigen.van('PRISCILLA').single.titel, 'Regarde-moi');
    expect(eigen.van('Dave').single.titel, 'Clash');
    expect(eigen.van('Stormzy'), isEmpty);
    lijst.add(t('Priscilla', 'Bric à brac'));
    nu = nu.add(const Duration(seconds: 2));
    expect(eigen.van('Priscilla'), hasLength(2));
  });

  test('elke bron vraagt wie het is, en niemand kiest nog zelf', () {
    String lees(String p) => File(p).readAsStringSync();
    expect(lees('lib/discography_service.dart'), contains('final w = bekendeMbid == null ? await ArtiestWijzer.vraag(naam) : null;'));
    expect(lees('lib/enrichment.dart'), isNot(contains('search/artist?q=\${Uri.encodeComponent(name)}&limit=1\'')));
    expect(lees('lib/artiestfoto_bronnen.dart'), contains('.discogsIdVoor(artiest)'));
    expect(lees('lib/recommend.dart'), contains('ArtiestWijzer.vast?.deezerVoor(name)'));
    expect(lees('lib/audiodb.dart'), contains('kiesAudioDbVoorWie('));
    final m = lees('lib/main.dart');
    // De artiestpagina vraagt alles op met de sleutel ([_naam]); de kale naam is er alleen om te tonen.
    final begin = m.indexOf('class _ArtistBrowsePageState'), pagina = m.substring(begin, m.indexOf('\nclass ', begin));
    expect('final naam = _naam;'.allMatches(pagina).length, greaterThanOrEqualTo(7));
    expect(pagina, isNot(matches(RegExp(r'(Voor|lees|schrijf|artistArt|fetchArtistImage|artiestVak)\(widget\.artist\.name'))));
    // En de vensters voor zijn foto tonen of zoeken nooit op die sleutel.
    expect('widget.artiest,'.allMatches(lees('lib/ui/foto_kiezen.dart')).length, lessThanOrEqualTo(4));
    expect(lees('lib/ui/foto_kiezen.dart'), contains('zoekwoorden(_naam, '));
    expect(m, contains('naam: ArtiestWijzer.kaal(naam),\n      beeld: beeld,'));
    expect(m.indexOf('await zetArtiestWijzer('), inInclusiveRange(0, m.indexOf('  runApp(\n')));
  });
}
