/// Is dit wel jouw plaat? Saber, 01-01-2027, bij *janet.* (1993) met het boekje en het jaartal van *Janet Jackson* (1982):
/// "Verkeerde boekje, je hebt album janet en janet. (met een punt) blijkbaar".
library;

import 'package:debridmusic/album_facts.dart';
import 'package:debridmusic/album_facts_resolver.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/editions.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/zelfde_plaat.dart';
import 'package:flutter_test/flutter_test.dart';

MbReleaseGroup groep(String id, String titel, {String type = 'Album', List<String> soort = const []}) =>
    MbReleaseGroup(id, titel, 'Janet', 'x', type, secondaryTypes: soort);

MbRelease persing(String id, List<String> nummers, {String titel = '', int jaar = 1993}) => MbRelease(
      mbid: id,
      title: titel,
      format: 'CD',
      trackCount: nummers.length,
      albumYear: jaar,
      tracks: [for (final (i, n) in nummers.indexed) MbTrack('${i + 1}', n, 200000)],
    );

class NepMb extends MusicBrainzService {
  List<MbReleaseGroup> gevonden = const [];
  Map<String, List<MbRelease>> groepen = {};
  final gebladerd = <String>[], gezocht = <String>[];

  /// Alleen op deze titel is er iets te vinden.
  String? alleenOp;

  @override
  Future<List<MbReleaseGroup>> searchReleaseGroups(String album, {String artist = '', int max = 25}) async {
    gezocht.add(album);
    return alleenOp == null || alleenOp == album ? gevonden : const [];
  }

  @override
  Future<List<MbRelease>> editionsOf(String releaseGroupId, {int max = 100, bool tracklists = false}) async {
    gebladerd.add(releaseGroupId);
    return groepen[releaseGroupId] ?? const [];
  }

  @override
  Future<MbRelease?> release(String mbid) async =>
      groepen.values.expand((l) => l).where((r) => r.mbid == mbid).firstOrNull;
}

class NepDiscogs extends DiscogsService {
  NepDiscogs(this.uitgave) : super(AppSettings());
  final DiscogsEdition? uitgave;

  @override
  Future<DiscogsEdition?> edition(String artist, String album, {int expectedTracks = 0, int? pinned}) async => uitgave;
}

Album plaat(String titel, String artiest, List<String> nummers) => Album(titel, artiest, [
      for (final (i, n) in nummers.indexed)
        Track(path: '/m/$titel/${i + 1}.flac', title: n, artist: artiest, album: titel, trackNo: i + 1),
    ]);

void main() {
  group('zelfde titel', () {
    test('wel: een andere uitgave, een ander streepje, of een cd met twee platen', () {
      for (final (mijn, hunne) in [
        ('Janet.', 'janet.'),
        ('Circus (Deluxe Version)', 'Circus'),
        ('Zanaka (Deluxe)', 'Zanaka (Édition limitée)'),
        ('Kaya - Deluxe Edition', 'Kaya'),
        ('Parade - Music From The Motion Picture Under The Cherry Moon', 'Parade'),
        ("Martika's Kitchen (Expanded Edition)", 'Martika’s Kitchen'),
        ('This Time I’m Swingin’!', 'This Time I’m Swingin’! / Pretty Baby'),
        ('HIStory - PAST, PRESENT AND FUTURE - BOOK I', 'HIStory: Past, Present and Future, Book I'),
      ]) {
        expect(zelfdePlaatTitel(mijn, hunne), isTrue, reason: '$mijn | $hunne');
      }
    });

    test('niet: een andere plaat waar jouw titel in voorkomt', () {
      for (final (mijn, hunne) in [
        ('Janet.', 'Janet Jackson'),
        ('Samson & Gert 1', 'Samson & Gert 10'),
        ('Carmen McRae', "Live at Ronnie Scott's"),
        ('The Best of Cerrone Productions', 'Cerrone 3: Supernature'),
        ('Parade - Music From The Motion Picture Under The Cherry Moon', 'Parade Around the World'),
        ('Greatest Hits - Volume 1', 'Greatest Hits - Volume 2'),
        ('Greatest Hits (Volume 1)', 'Greatest Hits (Volume 2)'),
        ('The Definitive Collection', 'Almighty Presents: Obsession'),
        ('!!!', '???'),
      ]) {
        expect(zelfdePlaatTitel(mijn, hunne), isFalse, reason: '$mijn | $hunne');
      }
    });
  });

  test('een verzamelaar met dezelfde titel van een ander is niet jouw plaat (Isabelle A, Bart Kaëll)', () {
    bool zelfde(String artiest, String album, String hunne) => zelfdePlaatArtiest(artiest, album, hunne);
    expect(zelfde('Isabelle A', 'Het Beste Van', 'Bart Kaëll'), isFalse);
    expect(zelfde('GIMS', 'Ceinture noire', 'Maître Gims'), isTrue);
    expect(zelfde('Janet Jackson', 'Janet.', 'Janet'), isTrue);
    expect(zelfde('Miami Sound Machine', 'The Essential Gloria Estefan', 'Gloria Estefan'), isTrue);
    expect(zelfde('Stevie Wonder', 'A Motown Christmas', 'Various'), isTrue);
    expect(zelfde('The Doors', 'L.A. Woman', 'The Verve'), isFalse, reason: 'the telt niet mee');
    expect(zelfde('Sash!', "It's My Life", ''), isTrue, reason: 'onbekend is geen nee');
  });

  group('welke plaat', () {
    final l = [groep('82', 'Janet Jackson'), groep('93', 'janet.'), groep('04', 'Janet Megamix 04')];

    test('dezelfde titel gaat voor op wat MusicBrainz bovenaan zet', () {
      expect(MusicBrainzService.pickReleaseGroup(l, single: false, titel: 'Janet.')?.mbid, '93');
      expect(MusicBrainzService.pickReleaseGroup(l, single: false)?.mbid, '82', reason: 'zonder titel zoals het was');
    });

    test('ook als jouw plaat een verzamelaar is; en bij gelijke titel telt de soort', () {
      final g = [groep('studio', 'Gold'), groep('verzamel', 'The Definitive Collection', soort: ['Compilation'])];
      expect(MusicBrainzService.pickReleaseGroup(g, single: false, titel: 'The Definitive Collection')?.mbid, 'verzamel');
      final h = [groep('single', 'Ben', type: 'Single'), groep('album', 'Ben')];
      expect(MusicBrainzService.pickReleaseGroup(h, single: false, titel: 'Ben')?.mbid, 'album');
      expect(MusicBrainzService.pickReleaseGroup(h, single: true, titel: 'Ben')?.mbid, 'single');
    });
  });

  // Van "Reckless" bestaan er twee: de plaat uit 1984 en een liveplaat uit 2025, en die zette MusicBrainz bovenaan.
  test('bij dezelfde titel gaat de gewone plaat voor op een liveplaat of een film', () {
    final l = [groep('live', 'Reckless', soort: ['Live']), groep('gewoon', 'Reckless')];
    expect(MusicBrainzService.pickReleaseGroup(l, single: false, titel: 'Reckless')?.mbid, 'gewoon');
    final d = [groep('film', 'Diana!', soort: ['Soundtrack']), groep('gewoon', 'Diana')];
    expect(MusicBrainzService.pickReleaseGroup(d, single: false, titel: 'Diana')?.mbid, 'gewoon');
    final s = [groep('single', 'Reckless', type: 'Single'), groep('live', 'Reckless', soort: ['Live'])];
    expect(MusicBrainzService.pickReleaseGroup(s, single: false, titel: 'Reckless')?.mbid, 'live', reason: 'een album blijft een album');
  });

  group('gegevens van je album', () {
    late NepMb mb;
    final janet = plaat('Janet.', 'Janet Jackson', ["That's The Way Love Goes"]);
    final debuut = persing('debuut', ['Say You Do', 'Young Love', 'Love and My Best Friend'], jaar: 1982);
    final echt = persing('echt', ['Morning', "That's the Way Love Goes", 'You Want This']);
    setUp(() => mb = NepMb()..groepen = {'82': [debuut], '93': [echt]});

    Future<AlbumFacts> zoek(Album a, {DiscogsEdition? bijDiscogs, String? vast, int? vastDiscogs}) => resolveAlbumFacts(a,
        uid: 'u',
        trackSetHash: 'h',
        mb: mb,
        settings: AppSettings(),
        pinnedMbid: vast,
        pinned: vastDiscogs,
        discogs: NepDiscogs(bijDiscogs));

    test('staat geen enkel nummer van je op de plaat, dan is het de jouwe niet', () async {
      mb.gevonden = [groep('82', 'Janet Jackson')];
      final f = await zoek(janet);
      expect(f.tracklist, isEmpty);
      expect(f.mbid, isNull);
      expect(f.year, isNull);
    });

    test('een andere spelling is geen andere plaat', () {
      bool erop(String hunne, String mijn) => staatErop([ChoiceTrack('1', hunne, 200)], plaat('x', 'y', [mijn]));
      expect(erop('Scared Up Yourself', 'Scared of Yourself'), isTrue);
      expect(erop('L’Envie', 'Lâ€™Envie'), isTrue);
      expect(erop('One & One (Radio Version)', 'One And One (Radio Vrs.)'), isTrue);
      expect(erop('Megamix', 'Saturday Night'), isFalse);
    });

    test('hij probeert elke vorm van de titel tot er een plaat is', () async {
      mb
        ..gevonden = [groep('93', 'janet.')]
        ..alleenOp = 'janet.';
      expect((await zoek(plaat('janet. - Single', 'Janet Jackson', ['Morning']))).mbid, 'echt');
      expect(mb.gezocht, ['janet. - Single', 'janet.']);
    });

    test('dan kijkt hij bij de volgende plaat', () async {
      mb.gevonden = [groep('82', 'Janet (debut)'), groep('93', 'Janet (album)')];
      final f = await zoek(janet);
      expect((f.mbid, f.year), ('echt', 1993));
      expect(mb.gebladerd, ['82', '93']);
    });

    test('een persing die het wel heeft wint van de kleinste', () async {
      mb.gevonden = [groep('93', 'janet.')];
      mb.groepen['93'] = [persing('kort', ['Intro']), persing('k2', ['Intro']), persing('k3', ['Intro']), echt, persing('lang', List.filled(9, 'Stilte'))];
      expect((await zoek(janet)).mbid, 'echt');
    });

    test('wat Discogs geeft moet ook van jou zijn', () async {
      DiscogsEdition uitgave(String nummer) => DiscogsEdition(releaseId: 5, format: 'CD', year: 1999, tracklist: [DiscogsTrack('1', nummer, '3:20', const [])]);
      expect((await zoek(janet, bijDiscogs: uitgave('Skylark'))).discogsRelease, isNull);
      expect((await zoek(janet, bijDiscogs: uitgave("That's The Way Love Goes"))).discogsRelease, 5);
      expect((await zoek(janet, bijDiscogs: uitgave('Skylark'), vastDiscogs: 5)).discogsRelease, 5, reason: 'jij koos hem');
    });

    test('wat jij vastzette blijft, ook als er geen nummer van klopt', () async {
      expect((await zoek(janet, vast: 'debuut')).mbid, 'debuut');
    });

    test('bewaarde gegevens van een andere plaat worden opnieuw gezocht, behalve wat jij koos', () {
      AlbumFacts feiten(List<String> l, {String? mbid, int? discogs, String bron = 'MusicBrainz'}) => AlbumFacts(
          uid: 'u', trackSetHash: 'h', updatedMs: 0, persingKeuze: kPersingKeuze, source: bron, mbid: mbid, discogsRelease: discogs, tracklist: [for (final t in l) ChoiceTrack('1', t, 200)]);
      expect(vanAnderePlaat(feiten(['Say You Do'], mbid: 'debuut'), janet), isTrue);
      expect(vanAnderePlaat(feiten(["That's the Way Love Goes", 'Morning'], mbid: 'echt'), janet), isFalse);
      expect(vanAnderePlaat(feiten(['Say You Do'], mbid: 'debuut'), janet, pinnedMbid: 'debuut'), isFalse);
      expect(vanAnderePlaat(feiten(['Say You Do'], discogs: 5), janet, pinned: 5), isFalse);
      expect(vanAnderePlaat(feiten(['Say You Do'], bron: 'AcoustID'), janet), isFalse, reason: 'dat hoorde hij aan het geluid');
      expect(vanAnderePlaat(feiten([]), janet), isFalse);
      expect(vanAnderePlaat(null, janet), isFalse);
      final f = feiten(['Say You Do'], mbid: 'debuut');
      expect(vanAnderePlaat(f, janet), isTrue);
      expect(vanAnderePlaat(f, plaat('Janet.', 'Janet Jackson', ['Say You Do'])), isFalse, reason: 'een verbeterde titel telt meteen');
      bool opnieuw(AlbumFacts f) => needsResolve(f, trackSetHash: 'h', nowMs: 0, album: janet);
      expect(opnieuw(feiten(['Say You Do'], mbid: 'debuut')), isTrue);
      expect(opnieuw(feiten(["That's the Way Love Goes"], mbid: 'echt')), isFalse);
    });

    test('een dubbele uitgave van Discogs met jouw nummers op één schijf: één keer opnieuw', () {
      AlbumFacts feiten(List<(String, String)> l, {int regel = 1, String bron = 'Discogs'}) => AlbumFacts(
          uid: 'u', trackSetHash: 'h', persingKeuze: regel, source: bron, discogsRelease: 5, tracklist: [for (final (p, t) in l) ChoiceTrack(p, t, 200)]);
      final twee = plaat('Janet.', 'Janet Jackson', ['Morning', "That's the Way Love Goes"]);
      bool opnieuw(AlbumFacts f, {int? vast}) => needsResolve(f, trackSetHash: 'h', nowMs: 0, album: twee, pinned: vast);
      const bundel = [('1-1', 'Morning'), ('1-2', "That's the Way Love Goes"), ('2-1', 'Velvet Rope')];
      expect(opnieuw(feiten(bundel)), isTrue);
      expect(opnieuw(feiten(bundel, regel: kPersingKeuze)), isFalse, reason: 'met de nieuwe regel gevonden: dan klopt het');
      expect(opnieuw(feiten(bundel), vast: 5), isFalse, reason: 'jij koos hem');
      expect(opnieuw(feiten(bundel, bron: 'MusicBrainz')), isFalse);
      expect(opnieuw(feiten([('1', 'Morning'), ('2', "That's the Way Love Goes")])), isFalse);
      expect(opnieuw(feiten([('1-1', 'Morning'), ('2-1', "That's the Way Love Goes")])), isFalse, reason: 'je hebt van beide schijven');
    });
  });
}
