// Een nummer dat uit een versiemap terug naar zijn album verhuist ("Spirit (cd)" → "Spirit"; Saber, 26-12-2026), krijgt
// een ander pad en dus een ander id. Alles wat aan het oude hing gaat mee: je correcties, wat je draaide, je hartjes en
// lijsten, en een rij die al loopt — hier en op je toestellen. Gemeten die dag, over 31 nummers: 7 met een correctie, 22
// met een speeltelling, 29 in de rij die speelde.
import 'dart:io';

import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/ids.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/versies.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory map;
  final sep = Platform.pathSeparator;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_scheef_');
    setAppDirForTest(map.path);
    versies.wis();
  });
  tearDown(() {
    versies.wis();
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  String pad(String plaat, String naam) => ['${map.path}${sep}muziek', 'Albums', 'Leona Lewis', plaat, naam].join(sep);
  LibraryStore bibliotheek(List<Track> nummers) {
    final lib = LibraryStore()
      ..rootPath = '${map.path}${sep}muziek'
      ..configDirOverride = map.path;
    lib.tracks.addAll(nummers);
    return lib..rebuildAlbums();
  }

  Track nummer(String p, {String album = 'Spirit'}) =>
      Track(path: p, title: 'Bleeding Love', artist: 'Leona Lewis', album: album, trackNo: 1);

  test('een rij die nog het oude pad kent, vindt het nummer in zijn album', () {
    final nu = pad('Spirit', '01 - Bleeding Love.flac');
    final lib = bibliotheek([nummer(nu)]);
    expect(lib.trackByPath(pad('Spirit (cd)', '01 - Bleeding Love.flac'))?.path, nu);
    expect(lib.trackByPath(pad('Spirit (cd)', '02 - Homeless.flac')), isNull);
    expect(lib.trackByPath(pad('Echo (cd)', '01 - Bleeding Love.flac')), isNull);
  });

  test('en een toestel dat nog het oude id vraagt, krijgt het ook', () {
    final nu = pad('Spirit', '01 - Bleeding Love.flac'), wortel = '${map.path}${sep}muziek';
    final c = LanCatalog(bibliotheek([nummer(nu)]));
    for (final soort in ['cd', 'studio', 'vinyl']) {
      expect(c.track(trackIdFor(pad('Spirit ($soort)', '01 - Bleeding Love.flac'), wortel))?.path, nu);
    }
    expect(c.track(trackIdFor(pad('Echo (cd)', '01 - Bleeding Love.flac'), wortel)), isNull);
  });

  test('je correctie verhuist mee, of het album er al stond of niet', () async {
    final oud = pad('Spirit (cd)', '01 - Bleeding Love.flac'), nu = pad('Spirit', '01 - Bleeding Love.flac');
    File('${map.path}${sep}corrections.json').writeAsStringSync(
        '{"${oud.replaceAll(r'\', r'\\')}":{"artist":"Leona Lewis","album":"Spirit"}}');
    final json = File('${map.path}${sep}corrections.json').readAsStringSync();
    for (final buren in [<Track>[], [nummer(pad('Spirit', '17 - Run.flac'))]]) {
      File('${map.path}${sep}corrections.json').writeAsStringSync(json);
      final lib = bibliotheek([nummer(oud, album: 'Spirit (cd)'), ...buren]);
      await lib.loadCorrections();
      expect(lib.correctionForTest(oud), isNotNull, reason: 'de opzet klopt');
      await lib.nummerTerugInAlbum(oud, nu);
      expect(lib.correctionForTest(nu), {'artist': 'Leona Lewis', 'album': 'Spirit'});
      expect(lib.correctionForTest(oud), isNull);
    }
  });

  test('wat je draaide, je hartjes, je oordeel, je lijsten en je koppelingen gaan mee naar het nieuwe id', () {
    final s = LanStateStore(File('${map.path}${sep}state.json'));
    s.favoriteTracks.addAll(['x', 'oud', 'nieuw']);
    s.plays['oud'] = PlayStat(count: 3, lastPlayedMs: 900);
    s.plays['nieuw'] = PlayStat(count: 2, lastPlayedMs: 500);
    s.ratings['oud'] = 'up';
    s.geopend['oud'] = {'at': 900, 'dev': 'tv'};
    s.geopend['nieuw'] = {'at': 500, 'dev': 'gsm'};
    s.overgeslagen['oud'] = {'d': 1, 'at': 100};
    s.playlists['p'] = Playlist(id: 'p', name: 'Feest', trackIds: ['a', 'oud', 'b'], updatedAt: 1)
      ..ai = {
        'nummers': [
          {'id': 'oud', 'titel': 'oud'}
        ]
      };
    s.verzamelingen['v'] = VerzamelingInfo(naam: 'V', koppelingen: ['oud'], updatedAt: 1);
    final rev = s.rev;

    s.nummersVerhuisd({'oud': 'nieuw'});
    expect(s.favoriteTracks, {'x', 'nieuw'});
    expect(s.plays.containsKey('oud'), isFalse);
    expect((s.plays['nieuw']!.count, s.plays['nieuw']!.lastPlayedMs), (5, 900), reason: 'het is hetzelfde liedje');
    expect(s.ratings, {'nieuw': 'up'});
    expect(s.geopend, {'nieuw': {'at': 900, 'dev': 'tv'}}, reason: 'de laatste keer telt');
    expect(s.overgeslagen, {'nieuw': {'d': 1, 'at': 100}});
    expect(s.playlists['p']!.trackIds, ['a', 'nieuw', 'b']);
    expect((s.playlists['p']!.ai!['nummers'] as List).single, {'id': 'nieuw', 'titel': 'oud'}, reason: 'alleen het id');
    expect(s.verzamelingen['v']!.koppelingen, ['nieuw']);
    expect(s.rev, greaterThan(rev), reason: 'je toestellen horen het');

    final na = s.rev;
    s.nummersVerhuisd({'onbekend': 'nieuw'});
    expect(s.rev, na, reason: 'niets aan gehangen: niets te melden');
  });

  test('aangesloten in de opruiming van de pc', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('library.nummerTerugInAlbum('));
    expect(main, contains('.nummersVerhuisd('));
  });
}
