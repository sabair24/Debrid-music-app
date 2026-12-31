// De vormen van een albumtitel om de tracklijst op te zoeken (23-10-2026): zonder tracklijst geen achterkant en geen
// cd-afbeelding, en 31 albums vonden er geen omdat hun naam een toevoeging droeg.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:debridmusic/album_facts_resolver.dart' show zoekTitelsVoorFeiten;
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/paths.dart';

void main() {
  test('de gewone titel eerst; daarna zonder " - Single" of " - EP", en zonder ondertitel', () {
    expect(zoekTitelsVoorFeiten('Sailor Song - Single'), ['Sailor Song - Single', 'Sailor Song']);
    expect(zoekTitelsVoorFeiten('Change My World - EP'), ['Change My World - EP', 'Change My World']);
    expect(zoekTitelsVoorFeiten('Parade - Music From The Motion Picture Under The Cherry Moon'),
        ['Parade - Music From The Motion Picture Under The Cherry Moon', 'Parade']);
    expect(zoekTitelsVoorFeiten('Nuttin Nuh Go So (2025 Remaster)'), ['Nuttin Nuh Go So'],
        reason: 'een haakje achteraan ging al weg');
    expect(zoekTitelsVoorFeiten('Brothers in Arms'), ['Brothers in Arms'], reason: 'een gewone titel: één vraag');
    expect(zoekTitelsVoorFeiten('Trip on This (The Remixes)'), ['Trip on This (The Remixes)'],
        reason: 'een haakje dat een andere opname noemt blijft');
  });

  test('aangesloten: de opzoeker probeert de vormen tot er een plaat is', () {
    final r = File('lib/album_facts_resolver.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(r, contains('for (final titel in zoekTitelsVoorFeiten(album.title)) {\n'
        '        groups = await mb.searchReleaseGroups(titel, artist: album.artist);\n'
        '        if (groups.isNotEmpty) break;'));
  });

  // 31-12-2026: "HIStory - Past, Present And Future - Book I" gaf nul platen (gemeten bij MusicBrainz), en dan werd het de
  // bootleg "HIStory Manila 1996". Zonder het losse streepje komt de echte wel.
  test('een los streepje gaat niet mee in de vraag; een streepje in een woord wel', () async {
    final map = Directory.systemTemp.createTempSync('zoektitels');
    setAppDirForTest(map.path);
    addTearDown(() => map.deleteSync(recursive: true));
    final gevraagd = <String>[], mb = MusicBrainzService();
    await http.runWithClient(() async {
      await mb.searchReleaseGroups('HIStory - Past, Present And Future - Book I', artist: 'Michael Jackson');
      await mb.searchReleases('AC-DC', 'Anti-Hero – Live');
    },
        () => MockClient((r) async {
              gevraagd.add(r.url.queryParameters['query']!);
              return http.Response('{}', 200, headers: {'content-type': 'application/json'});
            }));
    expect(gevraagd, [
      'artist:"Michael Jackson" AND releasegroup:"HIStory Past, Present And Future Book I"',
      r'artist:"AC\-DC" AND release:"Anti\-Hero Live"',
    ]);
  });
}
