// Een nummer dat door een beter bestand vervangen wordt, krijgt soms een ander id: dat hangt aan de bestandsnaam, en
// "02 - Jij bent de mooiste.mp3" wordt ".flac". Gezien op 31-12-2026 om 16:26 bij Laura Lynn: de lijst voor die avond wees
// daarna naar niets, en in de bibliotheek waren zo 17 nummers kwijt hoe vaak ze gespeeld waren.
import 'dart:io';

import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/ids.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/organize.dart' show parkeerMap;
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vervangen_id.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory map;
  late LibraryStore library;
  late LanStateStore staat;
  late Versieregister versies;
  late LanCatalog catalog;

  String pad(String rel) => '${map.path}/$rel'.replaceAll('/', Platform.pathSeparator);
  String id(String rel) => trackIdFor(pad(rel), map.path);
  void zet(List<String> rels) {
    library.tracks
      ..clear()
      ..addAll([
        for (final r in rels)
          Track(
              path: pad(r),
              title: r.split('/').last.split('.').first,
              artist: 'Laura Lynn',
              album: 'Voor jou',
              trackNo: 1,
              duration: const Duration(seconds: 182),
              isFlac: r.endsWith('.flac'),
              sizeBytes: 1000)
      ]);
    library.rebuildAlbums();
  }

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_vervangen_');
    library = LibraryStore()
      ..configDirOverride = map.path
      ..rootPath = map.path;
    staat = LanStateStore(File('${map.path}/state.json'));
    versies = Versieregister(bestand: () => '${map.path}/versies.json');
    catalog = LanCatalog(library);
    volgVervangen(versies, library, staat);
  });

  tearDown(() async {
    catalog.dispose();
    await staat.save();
    await library.bewaardVoorToets;
    map.deleteSync(recursive: true);
  });

  const mp3 = 'Albums/Laura Lynn/Voor jou/02 - Jij bent de mooiste.mp3';
  const flac = 'Albums/Laura Lynn/Voor jou/02 - Jij bent de mooiste.flac';

  test('DE KERN: mp3 → flac: de lijst, het hartje en de telling gaan mee, en wie het oude id vraagt krijgt het nieuwe', () {
    zet([mp3]);
    staat.applyOps([
      {'type': 'playlist.create', 'id': 'pl1', 'name': 'Oudejaarsavond', 'trackIds': <String>[], 'at': 1},
      {
        'type': 'playlist.ai',
        'id': 'pl1',
        'name': 'Oudejaarsavond',
        'trackIds': [id(mp3)],
        'ai': {
          'nummers': [
            {'a': 'Laura Lynn', 't': 'Jij bent de mooiste', 'id': id(mp3)}
          ]
        },
        'at': 2,
      },
    ]);
    staat.favoriteTracks.add(id(mp3));
    staat.plays[id(mp3)] = PlayStat(count: 3, lastPlayedMs: 5);

    versies.verhuisAnker(pad(mp3), pad(flac));
    zet([flac]);

    final lijst = staat.playlists['pl1']!;
    expect(lijst.trackIds, [id(flac)]);
    expect(((lijst.ai!['nummers'] as List).single as Map)['id'], id(flac));
    expect(staat.favoriteTracks, {id(flac)});
    expect(staat.plays[id(flac)]!.count, 3);
    // De rij die de tv al had, noemt het oude id nog.
    expect(catalog.track(id(mp3))?.path, pad(flac));
  });

  test('langs een tussennaam (eerst ernaast landen, dan op zijn plek), en daarna nog eens', () {
    const elders = 'Albums/Laura Lynn/Voor jou/2.flac';
    zet([elders]);
    staat.favoriteTracks.add(id(elders));
    versies.herNoem(pad(elders), pad('$flac.incoming'));
    versies.herNoem(pad('$flac.incoming'), pad(flac));
    zet([flac]);
    expect(staat.favoriteTracks, {id(flac)});
    expect(catalog.track(id(elders))?.path, pad(flac));

    const verder = 'Albums/Laura Lynn/Voor jou/02 - Jij bent de mooiste.aiff';
    versies.verhuisAnker(pad(flac), pad(verder));
    zet([verder]);
    expect(staat.favoriteTracks, {id(verder)});
    expect(catalog.track(id(elders))?.path, pad(verder), reason: 'ook wie nog het eerste id heeft');
  });

  test('terug naar wat er stond: het id wijst weer naar zichzelf', () {
    zet([mp3]);
    versies.verhuisAnker(pad(mp3), pad(flac));
    zet([flac]);
    versies.verhuisAnker(pad(flac), pad(mp3));
    zet([mp3]);
    expect(catalog.track(id(mp3))?.path, pad(mp3));
    expect(catalog.track(id(flac))?.path, pad(mp3));
  });

  test('wat verloor en naar _dubbel gaat, neemt niets mee', () {
    zet([mp3]);
    staat.favoriteTracks.add(id(mp3));
    versies.herNoem(pad(mp3), pad('$parkeerMap/02 - Jij bent de mooiste.mp3'));
    expect(staat.favoriteTracks, {id(mp3)});
  });

  test('een download die nog niet van jou was, of dezelfde naam: niets te onthouden', () async {
    zet([flac]);
    final rev = staat.rev;
    versies.herNoem(pad('_binnen/x.flac'), pad('Albums/Laura Lynn/Voor jou/03 - X.flac'));
    versies.verhuisAnker(pad(flac), pad(flac), soort: Kopiesoort.cd);
    expect(staat.rev, rev);
    await library.bewaardVoorToets;
    expect(File('${map.path}/samengevoegd.json').existsSync(), isFalse);
  });

  test('na een herstart kent hij het oude id nog', () async {
    zet([mp3]);
    versies.verhuisAnker(pad(mp3), pad(flac));
    await library.bewaardVoorToets;
    final weer = LibraryStore()
      ..configDirOverride = map.path
      ..rootPath = map.path;
    await weer.loadHidden();
    weer.tracks.add(Track(path: pad(flac), title: 'x', artist: 'y', album: 'z', isFlac: true, sizeBytes: 1));
    weer.rebuildAlbums();
    expect(weer.samengevoegdNummer(id(mp3))?.path, pad(flac));
  });
}
