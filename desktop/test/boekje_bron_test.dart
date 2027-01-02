import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/bron.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';

MbRelease uitgave(String id, String groep, {String formaat = 'CD', int scans = 0, String land = 'XE', String titel = 't', bool voor = true, String? streep}) => MbRelease(
    mbid: id,
    title: titel,
    artist: 'a',
    country: land,
    releaseGroupId: groep,
    format: formaat,
    barcode: streep,
    trackCount: 10,
    scanStand: (voor: voor && scans > 0, achter: false, aantal: scans));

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

  @override
  Future<DiscogsEdition?> edition(String artist, String album, {int expectedTracks = 0, int? pinned}) async => uitgave;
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
      'bootleg': [uitgave('manila', 'bootleg', formaat: 'Digital Media', scans: 1, titel: 'HIStory')],
      'echt': [uitgave('cd', 'echt', scans: 30)],
      'ander': [uitgave('fout', 'ander', scans: 50)],
    };
    mb.gevonden = [groep('ander', 'HIStory Tour'), groep('echt', 'HIStory: Past, Present and Future, Book I', soort: ['Compilation'])];
    const album = 'HIStory - PAST, PRESENT AND FUTURE - BOOK I';
    expect(await ids(BoekjeVraag(artiest: 'a', album: album, mbid: 'manila', hoes: Uint8List(1))), ['cd']);
    expect(await ids(const BoekjeVraag(artiest: 'a', album: album, mbid: 'manila')), isEmpty, reason: 'zonder hoes valt niets te vergelijken');
  });

  // Saber, 02-01-2027: "boekje van Jon secada, kan die scherper". Er zijn twee platen die zo heten, en alleen de eerste telde.
  test('heten twee platen hetzelfde, dan telt ook de tweede, en je hoes beslist', () async {
    mb.groepen = {
      '88': [uitgave('lp', '88', formaat: '12" Vinyl', scans: 1, titel: 'Jon Secada')],
      '92': [
        uitgave('cd', '92', scans: 11, titel: 'Jon Secada'),
        uitgave('bestand', '92', formaat: 'Digital Media', scans: 2, titel: 'Jon Secada'),
      ],
      'los': [uitgave('single', 'los', scans: 9, titel: 'Jon Secada')],
      'ander': [uitgave('ander', 'ander', scans: 9, titel: 'Heart, Soul & a Voice')],
    };
    mb.kunst['bestand'] = [MbImage('https://a/b.pdf', '', '', const ['Booklet'], false, false)];
    mb.gevonden = [
      groep('88', 'Jon Secada'),
      groep('ander', 'Heart, Soul & a Voice'),
      groep('92', 'Jon Secada'),
      const MbReleaseGroup('los', 'Jon Secada', 'a', 'x', 'Single'),
    ];
    final met = BoekjeVraag(artiest: 'Jon Secada', album: 'Jon Secada', hoes: Uint8List(1));
    expect(await ids(met), ['cd']);
    expect([for (final d in await bron.digitaal(met)) d.id], ['bestand']);
    const zonder = BoekjeVraag(artiest: 'Jon Secada', album: 'Jon Secada');
    expect(await ids(zonder), isEmpty, reason: 'zonder hoes weet niemand welke van de twee het is');
    expect(await bron.digitaal(zonder), isEmpty);
  });

  // Saber, 01-01-2027: "Verkeerde boekje, je hebt album janet en janet. (met een punt) blijkbaar".
  group('hangt je album aan een andere plaat', () {
    setUp(() {
      mb.groepen = {
        '82': [
          uitgave('debuut', '82', scans: 8, titel: 'Janet Jackson'),
          uitgave('zonder voorkant', '82', scans: 9, titel: 'Janet Jackson', voor: false),
        ],
        '93': [uitgave('echt', '93', scans: 6, titel: 'janet.')],
      };
      mb.gevonden = [groep('82', 'Janet Jackson'), groep('93', 'janet.')];
    });
    final hoes = Uint8List(1);
    Future<List<(String, bool)>> lijst(BoekjeVraag v) async => [for (final p in await bron.persingen(v)) (p.id, p.eigen)];

    test('dan telt die niet als jouw persing, en zoekt hij op de titel', () async {
      expect(await lijst(BoekjeVraag(artiest: 'a', album: 'Janet.', mbid: 'debuut', hoes: hoes)), [('debuut', false), ('echt', false)],
          reason: 'allebei moeten ze op je hoes lijken, en zonder voorkant valt dat niet te zien');
      expect(await lijst(const BoekjeVraag(artiest: 'a', album: 'Janet.', mbid: 'debuut')), [('echt', false)]);
    });

    test('wat jij vastzette is altijd jouw persing', () async {
      expect((await lijst(BoekjeVraag(artiest: 'a', album: 'Janet.', mbid: 'debuut', vast: 'mb:debuut', hoes: hoes))).first, ('debuut', true));
      expect(mb.gezocht, isEmpty);
    });

    test('vindt de titel alleen een andere plaat, dan is er zonder hoes niets', () async {
      mb.gevonden = [groep('82', 'Janet Jackson')];
      expect(await lijst(const BoekjeVraag(artiest: 'a', album: 'Janet.')), isEmpty);
      expect(await lijst(BoekjeVraag(artiest: 'a', album: 'Janet.', hoes: hoes)), [('debuut', false)]);
    });

    test('ook het digitale boekje komt van de plaat met jouw titel', () async {
      for (final (id, g, titel) in [('d82', '82', 'Janet Jackson'), ('d93', '93', 'janet.')]) {
        mb.groepen[g]!.add(uitgave(id, g, formaat: 'Digital Media', scans: 2, titel: titel));
        mb.kunst[id] = [MbImage('https://a/$id.pdf', '', '', const ['Booklet'], false, false)];
      }
      Future<List<String>> van(BoekjeVraag v) async => [for (final d in await bron.digitaal(v)) d.id];
      expect(await van(const BoekjeVraag(artiest: 'a', album: 'Janet.', mbid: 'debuut')), ['d93']);
      expect(await van(const BoekjeVraag(artiest: 'a', album: 'Janet.', mbid: 'debuut', vast: 'mb:debuut')), ['d82']);
      mb.gevonden = [groep('82', 'Janet Jackson')];
      expect(await van(const BoekjeVraag(artiest: 'a', album: 'Janet.')), isEmpty, reason: 'niets om mee te vergelijken');
      expect(await van(BoekjeVraag(artiest: 'a', album: 'Janet.', hoes: hoes)), ['d82']);
    });
  });

  test('de streepjescode van je uitgave bij Discogs wijst je persing aan, maar niet die van een andere plaat', () async {
    final d = NepDiscogs(), b = ArchiefBron(mb, () => d);
    mb.groepen = {
      'g': [uitgave('a', 'g', scans: 9), uitgave('b', 'g', scans: 4, streep: '12 34')],
    };
    mb.gevonden = [groep('g', 't')];
    Future<List<String>> eigen(String titel) async {
      d.uitgave = DiscogsEdition(releaseId: 5, format: 'CD', barcode: '1234', titel: titel, artiest: 'a');
      return [for (final p in await b.persingen(const BoekjeVraag(artiest: 'a', album: 't', discogs: 5))) if (p.eigen) p.id];
    }

    expect(await eigen('t'), ['b']);
    expect(await eigen('iets anders'), isEmpty);
  });

  // Isabelle A kreeg "Het Beste Van" van Bart Kaëll, en Samson & Gert 1 het boekje van deel 10.
  test('Discogs: is dit jouw plaat?', () {
    DiscogsEdition u(String titel, String artiest, {int id = 5}) => DiscogsEdition(releaseId: id, format: 'CD', titel: titel, artiest: artiest);
    bool jouw(String artiest, String album, DiscogsEdition e, {int? discogs, String vast = ''}) =>
        ArchiefBron.isJouwUitgave(BoekjeVraag(artiest: artiest, album: album, discogs: discogs, vast: vast), e);
    expect(jouw('Isabelle A', 'Het Beste Van', u('Het Beste Van', 'Bart Kaëll')), isFalse);
    expect(jouw('Samson & Gert', 'Samson & Gert 1', u('Samson & Gert 10', 'Samson & Gert')), isFalse);
    expect(jouw('Sister Sledge', 'We Are Family', u('We Are Family', 'Sister Sledge')), isTrue);
    expect(jouw('Ricky Martin', 'The Greatest Hits', u('The Greatest Hits', 'Various')), isFalse);
    expect(jouw('Stevie Wonder', 'A Motown Christmas', u('A Motown Christmas', 'Various'), discogs: 5), isTrue, reason: 'er staat een nummer van jou op');
    expect(jouw('Isabelle A', 'Het Beste Van', u('Het Beste Van', 'Bart Kaëll'), discogs: 5, vast: 'rel:5'), isTrue, reason: 'jij koos hem');
    expect(jouw('Iemand', 'Iets', u('', '')), isTrue, reason: 'onbekend is geen nee');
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
