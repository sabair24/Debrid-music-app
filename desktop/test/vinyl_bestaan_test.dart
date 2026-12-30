// De sectie "Vinyl & LP" en wat de app weet over vinyl per nummer (Saber, 12-11-2026: "ik wil bij de discographie van de
// artisten een volledige nieuwe sectie, Vinyl en Lp"). De persingen hieronder zijn ingekort uit de echte Discogs-uitslag
// van Spice Girls (artist_id 47109, format=Vinyl, type=release) van 12-11-2026.
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/discography_service.dart' show kiesDiscogsPagina, zelfdeDiscogsNaam;
import 'package:debridmusic/musicbrainz.dart' show discogsIdsUitRelaties;
import 'package:debridmusic/vinyl_bestaan.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

Map<String, dynamic> _p(int id, int master, String titel, List<String> formaat, {Object? jaar, String? hoes}) => {
      'id': id,
      'master_id': master,
      'title': 'Spice Girls - $titel',
      'format': formaat,
      'year': jaar ?? '',
      if (hoes != null) 'cover_image': hoes,
    };

final _spice = [
  _p(1, 10, 'Spice', ['Vinyl', 'LP', 'Album'], jaar: '1996', hoes: 'https://i.discogs.com/spice.jpg'),
  _p(2, 10, 'Spice', ['Vinyl', 'LP', 'Album', 'Reissue'], jaar: '2024'),
  _p(3, 10, 'Spice', ['Vinyl', 'LP', 'Album', 'Promo'], jaar: '1996'),
  _p(4, 20, 'Wannabe', ['Vinyl', '12"', '33 ⅓ RPM', 'Single'], jaar: '1996'),
  _p(5, 20, 'Wannabe', ['Vinyl', '7"', '45 RPM', 'Single'], jaar: '2026'),
  _p(6, 20, 'Wannabe', ['Vinyl', '12"', 'Unofficial Release'], jaar: '2015'),
  _p(7, 30, 'Wannabe 25', ['Vinyl', '12"', 'EP', 'Promo'], jaar: '2021'),
  _p(8, 0, 'Viva Forever', ['Vinyl', '12"', 'Single Sided', 'Unofficial Release'], jaar: '2015'),
  _p(9, 40, 'Spiceworld', ['Vinyl', 'LP', 'Album'], jaar: 1997),
];

/// Een tracklijst voor elke plaat in [_spice]: dan weet de app van elk nummer of het op vinyl staat.
const _alleNummers = {
  10: ['Wannabe', 'Love Thing'],
  20: ['Wannabe (Radio Edit)', 'Wannabe (Dave Way Alternative Mix)'],
  30: ['Wannabe (25 Mix)'],
  40: ['Spice Up Your Life'],
};

class _NepBron implements VinylBron {
  _NepBron({this.id = 47109, List<Map<String, dynamic>>? persingen, this.nummers = const {}})
      : _persingen = persingen ?? _spice;
  int? id;
  List<Map<String, dynamic>>? _persingen;
  bool volledig = true;
  int? aantal = 100;
  final Map<int, List<String>> nummers;
  int persingVragen = 0;
  final List<int> plaatVragen = [];

  @override
  Future<int?> discogsId(String artiest) async => id;

  @override
  Future<({List<Map<String, dynamic>> rijen, bool volledig})?> persingen(int discogsId) async {
    persingVragen++;
    final r = _persingen;
    return r == null ? null : (rijen: r, volledig: volledig);
  }

  @override
  Future<int?> uitgaven(int discogsId) async => aantal;

  @override
  Future<Map<String, dynamic>?> plaat({int? master, int? release}) async {
    plaatVragen.add(master ?? release ?? 0);
    final n = nummers[master ?? release];
    return n == null ? null : {'tracklist': [for (final t in n) {'type_': 'track', 'title': t}]};
  }
}

void main() {
  group('de persingen per plaat', () {
    test('DE KERN: per master samen, LP of single, promo apart, bootleg weg', () {
      final platen = {for (final p in vinylPlatenUit(_spice)) p.titel: p};
      expect(platen.keys, unorderedEquals(['Spice', 'Wannabe', 'Wannabe 25', 'Spiceworld']),
          reason: 'Viva Forever bestaat alleen als bootleg');
      final spice = platen['Spice']!;
      expect(spice.vorm, VinylVorm.lp);
      expect(spice.persingen, 2, reason: 'de promo telt niet als gewone persing');
      expect(spice.promos, 1);
      expect((spice.jaarVan, spice.jaarTot), (1996, 2024));
      expect(spice.master, 10);
      expect(spice.hoes, 'https://i.discogs.com/spice.jpg');
      final wannabe = platen['Wannabe']!;
      expect(wannabe.vorm, VinylVorm.single);
      expect(wannabe.persingen, 2, reason: 'de bootleg van 2015 telt niet mee');
      expect(wannabe.formaten, {'12"', '7"'});
      expect((wannabe.jaarVan, wannabe.jaarTot), (1996, 2026));
      expect(platen['Wannabe 25']!.getoond, isFalse, reason: 'alleen als promo: niet in de sectie, wel om te zoeken');
      expect(platen['Spiceworld']!.jaarVan, 1997, reason: 'een jaartal als getal mag ook');
    });

    test('in de sectie: LP\'s en singles apart, oudste eerst, zonder wat alleen promo is', () {
      // Omgekeerd aangeleverd: de volgorde komt van het jaar, niet van Discogs.
      final k = VinylKennis(discogsId: 47109, gemetenMs: 0, platen: vinylPlatenUit(_spice.reversed.toList()));
      expect(k.lps.map((p) => p.titel), ['Spice', 'Spiceworld']);
      expect(k.singles.map((p) => p.titel), ['Wannabe']);
    });

    test('de regel onder de tegel', () {
      final platen = {for (final p in vinylPlatenUit(_spice)) p.titel: p};
      expect(vinylOnderregel(platen['Spice']!), 'LP · 2 persingen · 1996–2024');
      expect(vinylOnderregel(platen['Wannabe']!), '12" · 7" · 2 persingen · 1996–2026');
      expect(vinylOnderregel(platen['Spiceworld']!), 'LP · 1 persing · 1997');
    });

    test('de tracklijst: nummers, ook onder een index; kopjes niet', () {
      expect(
          tracklijstUit({
            'tracklist': [
              {'type_': 'heading', 'title': 'Side A'},
              {'type_': 'track', 'title': 'Wannabe'},
              {
                'type_': 'index',
                'title': 'Medley',
                'sub_tracks': [
                  {'title': 'Say You\'ll Be There'},
                  {'title': '2 Become 1'}
                ]
              },
            ]
          }),
          ['Wannabe', 'Say You\'ll Be There', '2 Become 1']);
    });
  });

  group('bestaat dit nummer op vinyl?', () {
    test('DE KERN: dezelfde versie telt, een remix alleen voor zichzelf', () {
      expect(vinylNummerSleutel('Wannabe (Radio Edit)'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe - Radio Edit'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe (Single Version)'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe (Remastered 2011)'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe - 2011 Remaster'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe (feat. Jason Mraz)'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe feat. Jason Mraz'), vinylNummerSleutel('Wannabe'));
      expect(vinylNummerSleutel('Wannabe (Dave Way Alternative Mix)'), isNot(vinylNummerSleutel('Wannabe')));
      expect(vinylNummerSleutel('Wannabe (Live)'), isNot(vinylNummerSleutel('Wannabe')));
      expect(vinylNummerSleutel('Wannabe - Acoustic'), isNot(vinylNummerSleutel('Wannabe')));
    });

    test('de tweede lijst (12-11-2026): ″ is een inch, "(My Songs Version)" is het nummer, een taal of akoestisch niet', () {
      expect(vinylNummerSleutel('Get Outta My Dreams, Get Into My Car (7″ Version)'),
          vinylNummerSleutel('Get Outta My Dreams, Get Into My Car'));
      expect(vinylNummerSleutel('Get Outta My Dreams, Get Into My Car (7″ Edit)'),
          vinylNummerSleutel('Get Outta My Dreams, Get Into My Car'), reason: 'ook zonder het woord Version');
      expect(vinylNummerSleutel('Shape Of My Heart (My Songs Version)'), vinylNummerSleutel('Shape Of My Heart'));
      expect(vinylNummerSleutel('Si Te Vas (Spanish Version)'), isNot(vinylNummerSleutel('Si Te Vas')));
      expect(vinylNummerSleutel('Hello (Acoustic Version)'), isNot(vinylNummerSleutel('Hello')));
      expect(vinylNummerSleutel('Hello - Live Version'), isNot(vinylNummerSleutel('Hello')));
      expect(vinylNummerSleutel('Hello (Extended Version)'), isNot(vinylNummerSleutel('Hello')));
    });

    test('op de LP, op de single (ook een dubbele A-kant), en niet', () {
      final k = VinylKennis(discogsId: 1, gemetenMs: 0, platen: [
        const VinylPlaat(master: 10, titel: 'Spice', vorm: VinylVorm.lp, persingen: 2, nummers: ['Wannabe', 'Love Thing']),
        const VinylPlaat(master: 20, titel: 'Wannabe / 2 Become 1', vorm: VinylVorm.single, persingen: 1, nummers: [
          'Wannabe (Radio Edit)',
          'Wannabe (Dave Way Alternative Mix)',
        ]),
      ]);
      expect(k.bestaat('Love Thing'), isTrue);
      expect(k.bestaat('2 Become 1 - Single Version'), isTrue, reason: 'de A-kant in de titel van de single');
      expect(k.bestaat('Wannabe (Dave Way Alternative Mix)'), isTrue);
      expect(k.bestaat('Wannabe (Vocalpella)'), isFalse, reason: 'die remix staat op geen enkele plaat');
      expect(k.bestaat('Viva Forever'), isFalse);
    });

    test('een plaat zonder tracklijst: geen nee, want de app weet het niet', () {
      final k = VinylKennis(discogsId: 1, gemetenMs: 0, platen: const [
        VinylPlaat(master: 10, titel: 'Spice', vorm: VinylVorm.lp, persingen: 2),
        VinylPlaat(master: 20, titel: 'Wannabe', vorm: VinylVorm.single, persingen: 1, nummers: []),
      ]);
      expect(k.bestaat('Wannabe'), isTrue, reason: 'de single zegt het al');
      expect(k.bestaat('Viva Forever'), isNull);
    });

    test('een artiest zonder vinyl: nee, voor elk nummer', () {
      const k = VinylKennis(discogsId: 1, gemetenMs: 0, platen: []);
      expect(k.bestaat('Anything'), isFalse);
      expect(k.lps, isEmpty);
    });
  });

  group('de dienst', () {
    test('DE KERN: een bezoek haalt de persingen; een zoektocht de tracklijsten, plaat voor plaat tot het nummer er is',
        () async {
      final d = VinylBestaan();
      final bron = _NepBron(nummers: _alleNummers);
      final k = await d.voor('Spice Girls', bron);
      expect(k!.platen, hasLength(4));
      expect(bron.plaatVragen, isEmpty, reason: 'de artiestpagina vraagt geen tracklijsten');
      expect(d.bestaatOpVinyl('Spice Girls', 'Love Thing'), isNull, reason: 'nog niet bekend');
      expect(await d.bestaatMetNummers('Spice Girls', 'Love Thing', bron), isTrue);
      expect(bron.plaatVragen, [10], reason: 'de LP eerst, en stoppen zodra hij gevonden is');
      expect(await d.bestaatMetNummers('spice girls', 'Spice Up Your Life (Radio Edit)', bron), isTrue,
          reason: 'naam zonder hoofdletters; de tweede LP');
      expect(bron.plaatVragen, [10, 40]);
      expect(await d.bestaatMetNummers('Spice Girls', 'Viva Forever', bron), isFalse,
          reason: 'alle tracklijsten opgehaald, op geen enkele plaat');
      expect(bron.plaatVragen, [10, 40, 20, 30]);
      expect(d.bestaatOpVinyl('Spice Girls', 'Viva Forever'), isFalse, reason: 'en nu bekend zonder te vragen');
      await d.voor('Spice Girls', bron);
      expect(bron.persingVragen, 1, reason: 'binnen de week niet opnieuw');
      await d.voor('Spice Girls', bron, vers: true);
      expect(bron.persingVragen, 2);
      expect(d.bestaatOpVinyl('Spice Girls', 'Love Thing'), isTrue,
          reason: 'een tracklijst die er al was, blijft na het verversen');
      expect(bron.plaatVragen, hasLength(4));
    });

    test('meer persingen dan de app ophaalt (The Beatles): wat er staat klopt, maar nooit een nee', () async {
      final d = VinylBestaan();
      final bron = _NepBron(nummers: _alleNummers)..volledig = false;
      await d.voor('Spice Girls', bron);
      expect(await d.bestaatMetNummers('Spice Girls', 'Love Thing', bron), isTrue);
      expect(await d.bestaatMetNummers('Spice Girls', 'Viva Forever', bron), isNull,
          reason: 'die kan op een plaat staan die de app niet ophaalde');
      expect(d.bekend('Spice Girls')!.volledig, isFalse);
      expect(VinylKennis.uitJson(d.bekend('Spice Girls')!.toJson())!.volledig, isFalse, reason: 'ook na bewaren');
    });

    test('ouder dan een week: opnieuw bij Discogs', () async {
      final d = VinylBestaan();
      final bron = _NepBron();
      await d.voor('Spice Girls', bron);
      // Zelf de tijd terugzetten via een bewaard bestand van acht dagen oud.
      final map = await Directory.systemTemp.createTemp('vinyl_oud');
      addTearDown(() => map.delete(recursive: true));
      final f = File('${map.path}/vinyl_bestaan.json');
      final oud = VinylKennis(
          discogsId: 47109,
          gemetenMs: DateTime.now().subtract(const Duration(days: 8)).millisecondsSinceEpoch,
          platen: vinylPlatenUit(_spice));
      await f.writeAsString(jsonEncode({'spice girls': oud.toJson()}));
      final terug = VinylBestaan(bestand: f);
      final bron2 = _NepBron();
      await terug.voor('Spice Girls', bron2);
      expect(bron2.persingVragen, 1);
      expect(oud.isVers, isFalse);
    });

    test('een pagina zonder vinyl: alleen "nee" als hij echt een discografie heeft ("The Black-Eyed Peas": 0 uitgaven)',
        () async {
      final d = VinylBestaan();
      final leeg = _NepBron(persingen: const [])..aantal = 0;
      final k = await d.voor('The Black Eyed Peas', leeg);
      expect(k!.platen, isEmpty);
      expect(k.volledig, isFalse);
      expect(d.bestaatOpVinyl('The Black Eyed Peas', 'My Style'), isNull, reason: 'een lege pagina zegt niets');
      final echt = _NepBron(persingen: const [])..aantal = 40;
      await d.voor('Billie Eilish Digitaal', echt);
      expect(d.bestaatOpVinyl('Billie Eilish Digitaal', 'Iets'), isFalse,
          reason: 'veertig uitgaven en geen enkele op vinyl: dan bestaat er geen vinyl');
      final stil = _NepBron(persingen: const [])..aantal = null;
      await d.voor('Onbekend', stil);
      expect(d.bestaatOpVinyl('Onbekend', 'Iets'), isNull, reason: 'Discogs gaf het aantal niet');
    });

    test('Discogs weet het niet: wat er was blijft, en zonder iets is het antwoord null', () async {
      final d = VinylBestaan();
      final weg = _NepBron(id: null);
      expect(await d.voor('Celeste', weg), isNull);
      expect(d.bestaatOpVinyl('Celeste', 'Strange'), isNull, reason: 'geen antwoord is geen nee');
      final bron = _NepBron();
      await d.voor('Spice Girls', bron);
      bron._persingen = null;
      final k = await d.voor('Spice Girls', bron, vers: true);
      expect(k!.platen, hasLength(4), reason: 'een mislukte vraag gooit niets weg');
    });

    test('bewaren en inlezen', () async {
      final map = await Directory.systemTemp.createTemp('vinyl_bewaar');
      addTearDown(() => map.delete(recursive: true));
      final f = File('${map.path}/vinyl_bestaan.json');
      final d = VinylBestaan(bestand: f);
      final bron = _NepBron(nummers: {10: ['Love Thing']});
      await d.voor('Spice Girls', bron);
      await d.bestaatMetNummers('Spice Girls', 'Love Thing', bron);
      await d.bewaarNu();
      final terug = VinylBestaan(bestand: f);
      await terug.laad();
      expect(terug.bekend('Spice Girls')!.platen, hasLength(4));
      expect(terug.bestaatOpVinyl('Spice Girls', 'Love Thing'), isTrue);
    });
  });

  group('zoeken', () {
    Future<VinylBestaan> metSpice() async {
      final d = VinylBestaan();
      final bron = _NepBron(nummers: _alleNummers);
      await d.voor('Spice Girls', bron);
      await d.bestaatMetNummers('Spice Girls', 'Viva Forever', bron); // haalt elke tracklijst
      return d;
    }

    test('DE KERN: een vinylrip van een nummer dat nooit op vinyl verscheen, valt weg; de rest blijft', () async {
      final d = await metSpice();
      const paden = [
        'Muziek/Spice Girls - Spice (1996) [Vinyl 24-96]/05 - Viva Forever.flac',
        'Muziek/Spice Girls - Spice (1996) [FLAC]/05 - Viva Forever.flac',
      ];
      // 'Viva Forever' staat op geen van de platen (alleen als bootleg, en die tellen niet).
      expect(d.bekend('Spice Girls')!.platen.where((p) => p.nummers == null), isEmpty,
          reason: 'van elke plaat is de tracklijst bekend, anders zegt de app geen nee');
      expect(zonderNepVinyl(paden, 'Spice Girls', 'Viva Forever', (p) => p, dienst: d), [paden[1]]);
      expect(zonderNepVinyl(paden, 'Spice Girls', 'Love Thing', (p) => p, dienst: d), paden,
          reason: 'Love Thing staat op de LP: vinyl mag');
      expect(zonderNepVinyl(paden, 'Celeste', 'Strange', (p) => p, dienst: d), paden,
          reason: 'niets bekend over Celeste: geen antwoord is geen nee');
      expect(zonderNepVinyl(paden, '', 'Viva Forever', (p) => p, dienst: d), paden);
    });

    test('vóór een vinylzoektocht vraagt de app Discogs eerst', () async {
      final d = VinylBestaan();
      final bron = _NepBron(nummers: {..._alleNummers, 40: ['Stop']});
      vinylBronVoorZoeken = () => bron;
      addTearDown(() => vinylBronVoorZoeken = null);
      expect(await vinylVoorNummer('Spice Girls', 'Stop', dienst: d), isTrue);
      expect(await vinylVoorNummer('Spice Girls', 'Viva Forever', dienst: d), isFalse);
      expect(bron.persingVragen, 1, reason: 'binnen de week één keer');
      vinylBronVoorZoeken = null;
      expect(await vinylVoorNummer('Milow', 'Ayo Technology', dienst: d), isNull, reason: 'zonder bron vraagt hij niets');
    });

    test('het menu grijs: alleen als GEEN van de nummers op vinyl bestaat', () async {
      final d = await metSpice();
      expect(geenVinylBekend([(artiest: 'Spice Girls', titel: 'Viva Forever')], dienst: d), isTrue);
      expect(
          geenVinylBekend(
              [(artiest: 'Spice Girls', titel: 'Viva Forever'), (artiest: 'Spice Girls', titel: 'Wannabe')],
              dienst: d),
          isFalse);
      expect(geenVinylBekend([(artiest: 'Celeste', titel: 'Strange')], dienst: d), isFalse, reason: 'onbekend');
      expect(geenVinylBekend(const [], dienst: d), isFalse);
    });

    test('aangesloten: elke automatische keuze, de vinylvragen en het menu', () {
      final o = _bron('lib/online.dart');
      expect(RegExp(r'zonderNepVinyl\(').allMatches(o).length, 4,
          reason: 'de gewone keuze, opwaarderen, de radio en de wensen/soorten/jacht');
      expect(o, contains("          zonderNepVinyl(candidates, authority?.artist ?? '', authority?.title ?? '', (f) => f.filename),"));
      expect(o, contains('        if (await vinylVoorNummer(v.artiest, v.titel) == false) geen.add(v);'));
      expect(o, contains('          vragen.verwijder(v.pad);'));
      final m = _bron('lib/main.dart');
      expect(m, contains('  vinylBronVoorZoeken = () => DiscographyService(CatalogService(), musicbrainz, DiscogsService(settings)).vinylBron();'));
      expect(m, contains('            uit: s == Kopiesoort.vinyl && geenVinyl),'));
    });
  });

  // 12-11-2026, de eerste lijst over Sabers vinyl: 60 keer "nee", ook voor Adele "Hello" en John Lennon "Imagine".
  // MusicBrainz noemde meer Discogs-pagina's, en de app nam de eerste: een pagina onder de echte naam, zonder vinyl.
  group('de juiste Discogs-pagina', () {
    Map<String, dynamic> rel(int id) => {'type': 'discogs', 'url': {'resource': 'https://www.discogs.com/artist/$id'}};

    test('DE KERN: de pagina die zo heet als de artiest, niet de eerste', () async {
      final namen = {1638187: 'Adele Adkins', 819015: 'Adele (3)', 2053803: "Booker Table And The Maitre D's",
          46481: 'John Lennon', 779927: 'Lennon-McCartney', 156117: 'Eithne Ni Bhraonain', 9807: 'Enya'};
      Future<String?> naam(int id) async => namen[id];
      expect(discogsIdsUitRelaties([rel(1638187), rel(819015)]), [1638187, 819015]);
      expect(await kiesDiscogsPagina('Adele', [1638187, 819015], naam), 819015);
      expect(await kiesDiscogsPagina('John Lennon', [2053803, 46481, 779927], naam), 46481);
      expect(await kiesDiscogsPagina('Enya', [156117, 9807], naam), 9807);
    });

    test('één pagina: die, zonder te vragen; geen die zo heet: de eerste, zoals vroeger', () async {
      var gevraagd = 0;
      Future<String?> naam(int id) async {
        gevraagd++;
        return 'Iets anders';
      }

      expect(await kiesDiscogsPagina('Milow', [816797], naam), 816797);
      expect(gevraagd, 0);
      expect(await kiesDiscogsPagina('Milow', [1, 2], naam), 1);
      expect(await kiesDiscogsPagina('Milow', const [], naam), isNull);
    });

    test('de naam: Discogs nummert naamgenoten, een ander streepje telt niet', () {
      expect(zelfdeDiscogsNaam('Adele', 'Adele (3)'), isTrue);
      expect(zelfdeDiscogsNaam('a‐ha', 'a-ha'), isTrue);
      expect(zelfdeDiscogsNaam('Beyoncé', 'Beyonce'), isTrue);
      expect(zelfdeDiscogsNaam('Enya', 'Eithne Ni Bhraonain'), isFalse);
      expect(zelfdeDiscogsNaam('Adele', 'Adele Adkins'), isFalse);
    });

    test('wat met de verkeerde pagina bewaard werd (vóór vorm 2), telt niet meer', () {
      expect(VinylKennis.uitJson({'id': 1638187, 'ms': 1, 'platen': []}), isNull);
      expect(VinylKennis.uitJson(const VinylKennis(discogsId: 819015, gemetenMs: 1, platen: []).toJson()), isNotNull);
    });

    test('aangesloten: de discografie kiest, en vinyl alleen op een pagina met de naam van de artiest', () {
      final ds = _bron('lib/discography_service.dart');
      expect(ds, contains('        final id = await kiesDiscogsPagina(naam, await mb.discogsArtistIds(mbid), discogs.artiestNaam);'));
      expect(ds, contains('      final id = await kiesDiscogsPagina(w.naam, w.discogs, discogs.artiestNaam);'));
      expect(ds, contains('    return n != null && zelfdeDiscogsNaam(ArtiestWijzer.kaal(artiest), n) ? id : null;'));
    });
  });

  test('aangesloten: Discogs op het artiestnummer en vers, de artiestpagina toont de sectie na de discografie', () {
    final dg = _bron('lib/discogs.dart');
    expect(dg, contains("'https://api.discogs.com/database/search?artist_id=\$artistId&format=Vinyl&type=release&per_page=100&page=\$p',\n          vers: true);"));
    expect(dg, contains('    final cached = vers ? null : await _readCache(url);'));
    expect(dg, contains('      if (p == maxPaginas) volledig = false;'), reason: 'een halve lijst zegt nooit nee');
    final ds = _bron('lib/discography_service.dart');
    expect(ds, contains('    final id = await _svc.discogsIdVoor(artiest, bekendeMbid: _mbid);'));
    final m = _bron('lib/main.dart');
    expect(m, contains('    unawaited(_laadVinyl(svc, mbid));\n'));
    // Zoek je een liedje bij deze artiest, dan maakt ook het vinyl even plaats (30-12-2026).
    const regel = '          if (!_lied.actief) ..._vinylSectie(_eigenVinyl(lib, mine)),\n';
    expect(m, contains(regel));
    final na = m.indexOf(regel);
    expect(na, greaterThan(m.indexOf('            for (final blok in blokken) ...[')), reason: 'ná de discografie');
    expect(na, lessThan(m.indexOf("child: _sectionTitle('Over \${widget.artist.name}',")), reason: 'vóór de biografie');
  });
}

