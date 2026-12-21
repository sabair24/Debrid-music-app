// Een toestel vraagt de discografie eerst aan de pc (discography_service.dart, `/api/discografie`; Saber, 21-12-2026: "dat
// laden van artiesten duurt toch altijd heel lang"). En de fout uit 3.9.833: op een toestel telde elke discografie weer als
// eerste bezoek, omdat "wie het is" daar meestal niet bekend is.
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/artiestwie.dart';
import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/discography.dart';
import 'package:debridmusic/discography_service.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/organize.dart' show artistKey;
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory map;
  final sep = Platform.pathSeparator;
  DiscographyService disco() => DiscographyService(CatalogService(), MusicBrainzService(), DiscogsService(AppSettings()));

  Map<String, dynamic> lijst(List<String> titels, {required int op}) => {
        'fetchedMs': op,
        'zeefHoezen': true,
        'releases': [
          for (final t in titels) {'t': t, 'k': 'album', 'd': '2001-01-01', 's': ['deezer']},
        ],
      };
  List<String> titels(DiscoCache? c) => [for (final r in c?.releases ?? const <DiscoRelease>[]) r.title];
  int nu() => DateTime.now().millisecondsSinceEpoch;

  setUp(() {
    map = Directory.systemTemp.createTempSync('disco_pc');
    setAppDirForTest(map.path);
  });
  tearDown(() {
    DiscographyService.vanDePc = null;
    ArtiestWijzer.vast = null;
  });

  test('DE KERN: geen eigen lijst, dan die van de pc; en die staat daarna ook hier, als van de pc', () async {
    final gevraagd = <String>[];
    DiscographyService.vanDePc = (n) async {
      gevraagd.add(n);
      return lijst(['Van de pc'], op: nu());
    };
    final c = await disco().lees('Tragedie');
    expect(titels(c), ['Van de pc']);
    expect(c!.vanPc, isTrue);
    final weer = await disco().lees('Tragedie');
    expect(titels(weer), ['Van de pc']);
    expect(weer!.vanPc, isTrue, reason: 'anders haalt het toestel hem bij het volgende bezoek toch weer zelf');
    expect(gevraagd, ['Tragedie'], reason: 'de tweede keer uit de eigen kopie');
  });

  test('een eigen lijst gaat voor, en de pc wordt niet gevraagd', () async {
    await disco().schrijf('Tragedie', [DiscoRelease(title: 'Eigen', kind: RecordKind.album, firstDate: '2001-01-01')]);
    DiscographyService.vanDePc = (_) async => fail('niet nodig');
    final c = await disco().lees('Tragedie');
    expect(titels(c), ['Eigen']);
    expect(c!.vanPc, isFalse);
  });

  test('een oude kopie van de pc: eerst kijken of de pc een nieuwere heeft', () async {
    final oud = nu() - const Duration(days: 9).inMilliseconds;
    DiscographyService.vanDePc = (_) async => lijst(['Oud'], op: oud);
    await disco().lees('Tragedie');
    DiscographyService.vanDePc = (_) async => lijst(['Nieuw'], op: nu());
    expect(titels(await disco().lees('Tragedie')), ['Nieuw']);
  });

  test('een oude kopie en geen pc: dan de oude kopie, niet niets', () async {
    final oud = nu() - const Duration(days: 9).inMilliseconds;
    DiscographyService.vanDePc = (_) async => lijst(['Oud'], op: oud);
    await disco().lees('Tragedie');
    DiscographyService.vanDePc = (_) async => null;
    expect(titels(await disco().lees('Tragedie')), ['Oud']);
    DiscographyService.vanDePc = (_) async => throw const SocketException('weg');
    expect(titels(await disco().lees('Tragedie')), ['Oud']);
  });

  test('een lege of onleesbare lijst van de pc telt als geen', () async {
    DiscographyService.vanDePc = (_) async => {'fetchedMs': nu(), 'releases': []};
    expect(await disco().lees('Tragedie'), isNull);
    DiscographyService.vanDePc = (_) async => {'iets': 'anders'};
    expect(await disco().lees('Tragedie'), isNull);
  });

  test('de pc geeft wat hij heeft, ook onderweg; en niets als hij niets heeft', () async {
    expect(weigerVanBuiten('/api/discografie', 'GET'), isNull);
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
    expect(await pc.discografie('Tragedie'), isNull);
    await disco().schrijf('Tragedie', [DiscoRelease(title: 'Op de pc', kind: RecordKind.album, firstDate: '2001-01-01')]);
    final j = await pc.discografie('Tragedie');
    expect([for (final r in j!['releases'] as List) (r as Map)['t']], ['Op de pc']);
  });

  test('de pc geeft een lijst van het vorige schema alleen als vaststaat dat niemand anders zo heet', () async {
    final oud = DiscographyService.bestandVoor('Tragedie', schema: DiscographyService.vorigSchema)
      ..parent.createSync(recursive: true);
    oud.writeAsStringSync(jsonEncode(lijst(['Van vroeger'], op: nu())));
    expect(await disco().voorToestel('Tragedie'), isNull, reason: 'nog niet bekend wie het is');
    Future<void> bekend({required bool naamgenoten}) async {
      final f = File('${map.path}${sep}wie_${naamgenoten ? 1 : 0}.json');
      final ms = DateTime.now().millisecondsSinceEpoch;
      f.writeAsStringSync(jsonEncode({
        'v': 1,
        'thuis': {
          artistKey('Tragedie'): {'n': 'Tragedie', 'd': 1799, 'b': 1, 'e': 1, if (naamgenoten) 'g': 1, 'ms': ms},
        },
        'personen': {
          'dz1799': {'m': 'f2a9974c-03ea-4272-905f-c2695a741a13', if (naamgenoten) 'g': 1, 'ms': ms},
        },
      }));
      ArtiestWijzer.vast = ArtiestWijzer(_Zwijgt(), bestand: f);
      await ArtiestWijzer.vast!.laad();
    }

    await bekend(naamgenoten: false);
    expect(ArtiestWijzer.vast!.bekend('Tragedie')?.mbKlaar, isTrue);
    expect([for (final r in (await disco().voorToestel('Tragedie'))!['releases'] as List) (r as Map)['t']],
        ['Van vroeger']);
    await bekend(naamgenoten: true);
    expect(await disco().voorToestel('Tragedie'), isNull, reason: 'er heten er meer zo');
  });
}

/// Zonder internet: alles wat hier nodig is, staat in het bestand van de wijzer.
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
