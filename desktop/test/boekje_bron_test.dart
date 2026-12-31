import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/bron.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';

MbRelease uitgave(String id, String groep, {String formaat = 'CD', int scans = 0, String land = 'XE'}) => MbRelease(
    mbid: id,
    title: 't',
    artist: 'a',
    country: land,
    releaseGroupId: groep,
    format: formaat,
    trackCount: 10,
    scanStand: (voor: scans > 0, achter: false, aantal: scans));

class NepMb extends MusicBrainzService {
  Map<String, List<MbRelease>> groepen = {};
  List<MbReleaseGroup> gevonden = const [];
  final gezocht = <String>[];
  bool storing = false;

  @override
  Future<MbRelease?> release(String mbid) async {
    if (storing) MusicBrainzService.transportErrors++;
    return storing ? null : groepen.values.expand((l) => l).where((r) => r.mbid == mbid).firstOrNull;
  }

  @override
  Future<List<MbRelease>> editionsOf(String releaseGroupId, {int max = 100, bool tracklists = false}) async =>
      groepen[releaseGroupId] ?? const [];

  @override
  Future<List<MbReleaseGroup>> searchReleaseGroups(String album, {String artist = '', int max = 25}) async {
    gezocht.add(album);
    return gevonden;
  }
}

MbReleaseGroup groep(String id, String titel, {List<String> soort = const []}) =>
    MbReleaseGroup(id, titel, 'a', 'x', 'Album', secondaryTypes: soort);

void main() {
  late NepMb mb;
  late ArchiefBron bron;
  setUp(() {
    mb = NepMb();
    bron = ArchiefBron(mb, () => DiscogsService(AppSettings()));
  });
  Future<List<String>> ids(BoekjeVraag v) async => [for (final p in await bron.persingen(v)) p.id];

  test('je eigen persing vooraan, dan de meeste scans; geen lp, geen bestand, niets uit Japan', () async {
    mb.groepen = {
      'g': [
        uitgave('veel', 'g', scans: 20),
        uitgave('lp', 'g', formaat: '12" Vinyl', scans: 40),
        uitgave('mijn', 'g', scans: 5),
        uitgave('jp', 'g', scans: 60, land: 'JP'),
        uitgave('bestand', 'g', formaat: 'Digital Media', scans: 30),
      ]
    };
    expect(await ids(const BoekjeVraag(artiest: 'a', album: 't', mbid: 'mijn')), ['mijn', 'veel']);
    expect(mb.gezocht, isEmpty, reason: 'er is al genoeg');
  });

  // Gemeten op 31-12-2026: HIStory hing aan de bootleg "HIStory Manila 1996", één digitale uitgave.
  test('hangt je album aan een plaat zonder scans, dan ook op de titel zoeken', () async {
    mb.groepen = {
      'bootleg': [uitgave('manila', 'bootleg', formaat: 'Digital Media', scans: 1)],
      'echt': [uitgave('cd', 'echt', scans: 30)],
      'ander': [uitgave('fout', 'ander', scans: 50)],
    };
    mb.gevonden = [groep('ander', 'HIStory Tour'), groep('echt', 'HIStory: Past, Present and Future, Book I', soort: ['Compilation'])];
    const album = 'HIStory - PAST, PRESENT AND FUTURE - BOOK I';
    expect(await ids(BoekjeVraag(artiest: 'a', album: album, mbid: 'manila', hoes: Uint8List(1))), ['cd']);
    expect(await ids(const BoekjeVraag(artiest: 'a', album: album, mbid: 'manila')), isEmpty, reason: 'zonder hoes valt niets te vergelijken');
  });

  test('dezelfde plaat telt niet dubbel, en je eigen persing blijft vooraan', () async {
    mb.groepen = {
      'g': [uitgave('mijn', 'g', scans: 2), uitgave('b', 'g', scans: 3)],
    };
    mb.gevonden = [groep('g', 't')];
    expect(await ids(BoekjeVraag(artiest: 'a', album: 't', mbid: 'mijn', hoes: Uint8List(1))), ['mijn', 'b']);
  });

  test('een bron die niet antwoordt is geen "geen boekje"', () async {
    mb.storing = true;
    await expectLater(bron.persingen(const BoekjeVraag(artiest: 'a', album: 't', mbid: 'mijn')), throwsA(isA<BoekjeStoring>()));
  });
}
