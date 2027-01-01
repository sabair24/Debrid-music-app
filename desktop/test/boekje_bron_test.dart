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
  final kunst = <String, List<MbImage>>{};
  final kunstGevraagd = <String>[];

  @override
  Future<List<MbImage>> art(String mbid) async {
    kunstGevraagd.add(mbid);
    if (!kunst.containsKey(mbid)) MusicBrainzService.transportErrors++;
    return kunst[mbid] ?? const [];
  }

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

class NepDiscogs extends DiscogsService {
  NepDiscogs() : super(AppSettings()..discogsToken = 'nep');
  List<int> cds = const [];
  DiscogsEdition? uitgave;
  bool storing = false;
  final niet = <int?>[];

  @override
  Future<List<int>> andereCds(String artist, String album, {int? niet}) async {
    this.niet.add(niet);
    if (storing) DiscogsService.transportErrors++;
    return storing ? const [] : cds;
  }

  @override
  Future<DiscogsEdition?> release(int id, {int? albumYear}) async => uitgave;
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

  group('het digitale boekje', () {
    MbImage beeld(String naam, List<String> soort) => MbImage('https://a/$naam', 'https://a/$naam-k', 'https://a/$naam-g', soort, false, false);
    final pdf = beeld('boek.PDF', ['Booklet']), voor = beeld('voor.jpg', ['Front']);
    const v = BoekjeVraag(artiest: 'a', album: 't', mbid: 'cd');

    test('alleen van een bestand, met het adres van de pdf en van de hoes', () async {
      mb.groepen = {
        'g': [
          uitgave('cd', 'g', scans: 12),
          uitgave('kaal', 'g', formaat: 'Digital Media', scans: 1),
          uitgave('zonder', 'g', formaat: 'Digital Media', scans: 2),
          uitgave('met', 'g', formaat: 'Digital Media', scans: 2),
          uitgave('jp', 'g', formaat: 'Digital Media', scans: 9, land: 'JP'),
        ]
      };
      mb.kunst.addAll({
        'zonder': [voor, beeld('achter.jpg', ['Back'])],
        'met': [voor, pdf],
      });
      expect(await bron.digitaal(v), [(id: 'met', pdf: 'https://a/boek.PDF', voor: 'https://a/voor.jpg-k')]);
      expect(mb.kunstGevraagd, unorderedEquals(['zonder', 'met']), reason: 'één afbeelding is alleen de hoes');
      expect([for (final s in await bron.scans('met')) s.vol], ['https://a/voor.jpg'], reason: 'bij de scans hoort hij niet');
    });

    test('zonder persing op de titel, en na vier uitgaven is het genoeg', () async {
      mb.groepen = {
        'g': [for (var i = 0; i < 6; i++) uitgave('d$i', 'g', formaat: 'Digital Media', scans: 2)],
      };
      for (var i = 0; i < 6; i++) {
        mb.kunst['d$i'] = [voor];
      }
      mb.gevonden = [groep('g', 't')];
      expect(await bron.digitaal(const BoekjeVraag(artiest: 'a', album: 't')), isEmpty);
      expect(mb.kunstGevraagd.length, 4);
    });

    test('een pdf die geen boekje is telt niet, en zwijgt het archief dan is dat geen nee', () async {
      mb.groepen = {
        'g': [uitgave('cd', 'g', scans: 12), uitgave('d', 'g', formaat: 'Digital Media', scans: 2)],
      };
      mb.kunst['d'] = [voor, beeld('poster.pdf', ['Poster'])];
      expect(await bron.digitaal(v), isEmpty);
      mb.kunst.clear();
      await expectLater(bron.digitaal(v), throwsA(isA<BoekjeStoring>()));
    });
  });

  test('een bron die niet antwoordt is geen "geen boekje"', () async {
    mb.storing = true;
    await expectLater(bron.persingen(const BoekjeVraag(artiest: 'a', album: 't', mbid: 'mijn')), throwsA(isA<BoekjeStoring>()));
  });

  group('Discogs: andere cd\'s van dezelfde plaat', () {
    DiscogsVersion versie(int id, {String land = 'France'}) => DiscogsVersion(id, 'CD, Album', 'CD', 'l', 'c', land, '1995');

    test('zonder je eigen uitgave en zonder Japan', () {
      expect(DiscogsService.andereCdsUit([versie(1), versie(2, land: 'Japan'), versie(3), versie(4)], niet: 3).toSet(), {1, 4});
    });

    test('een antwoord zonder andere is leeg, geen antwoord is een storing', () async {
      final d = NepDiscogs();
      final b = ArchiefBron(mb, () => d);
      const v = BoekjeVraag(artiest: 'a', album: 't');
      expect(await b.discogsAndere(v, '12'), isEmpty);
      expect(d.niet, [12]);
      d.cds = [8, 9];
      expect(await b.discogsAndere(v, null), ['8', '9']);
      d.storing = true;
      await expectLater(b.discogsAndere(v, null), throwsA(isA<BoekjeStoring>()));
      await expectLater(b.discogsScans('8'), throwsA(isA<BoekjeStoring>()), reason: 'een uitgave die bestaat hoort te antwoorden');
    });

    test('zonder sleutel van Discogs wordt er niets gevraagd', () async {
      expect(await bron.discogsAndere(const BoekjeVraag(artiest: 'a', album: 't'), null), isEmpty);
      expect(await bron.discogsScans('8'), isEmpty);
    });
  });
}
