/// Van een gevraagd nummer of album naar wat er echt bestaat. De catalogi zijn nagespeeld met opgenomen antwoorden en
/// met de rangen die op 17-12-2026 bij Deezer gemeten zijn.
library;

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:debridmusic/recommend.dart';
import 'package:debridmusic/versie_zoeker.dart';
import 'package:flutter_test/flutter_test.dart';

import 'versie_gegevens.dart';

({CatalogTrackHit hit, int rang}) _t(String artiest, String titel, int rang, [int seconden = 200]) =>
    (hit: CatalogTrackHit(titel, artiest, null, album: titel, seconden: seconden), rang: rang);

void main() {
  late List<String> vragen;

  VersieZoeker zoeker(DeezerTreffers? Function(String q) deezer, {List<RecTrack>? Function(String q)? itunes}) =>
      VersieZoeker(deezer: (q) async {
        vragen.add(q);
        return deezer(q);
      }, itunes: (q) async => itunes == null ? const [] : itunes(q));

  /// De opgenomen antwoorden, op de titel in de vraag.
  VersieZoeker opgenomen() => zoeker(
      (q) => [
            for (final o in opnames)
              if (q.toLowerCase().contains(o.titel.toLowerCase())) ...o.deezer,
            if (q.contains('stapleton')) _t('Adele', 'Easy On Me (with Chris Stapleton)', 400000, 224),
          ],
      itunes: (q) => [
            for (final o in opnames)
              if (q.toLowerCase().contains(o.titel.toLowerCase())) ...o.itunes
          ]);

  setUp(() => vragen = []);

  test('"download voor mij alane van wes": zeker, in één vraag', () async {
    final v = await opgenomen().vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane'));
    expect(v.soort, VondstSoort.zeker);
    expect(v.keuze!.seconden, 219);
    expect(v.versies.alle.length, greaterThan(15), reason: 'de andere staan eronder');
    expect(vragen, ['Wes Alane']);
  });

  test('een mix buiten de eerste honderd: nog eens, met de naam erbij', () async {
    final v = await opgenomen()
        .vind(const OpdrachtItem(artiest: 'Adele', titel: 'Easy On Me', versie: 'met Chris Stapleton'));
    expect(v.soort, VondstSoort.zeker);
    expect(v.keuze!.met, 'Chris Stapleton');
    expect(vragen, ['Adele Easy On Me', 'Adele Easy On Me chris stapleton']);
  });

  test('een mix die nergens staat: de andere versies', () async {
    final v = await opgenomen().vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane', versie: 'tiesto remix'));
    expect(v.soort, VondstSoort.mixOnbekend);
    expect(v.mogelijk, isNotEmpty);
  });

  test('de verkeerde artiest: wie heeft het dan wel?', () async {
    final v = await opgenomen().vind(const OpdrachtItem(artiest: 'Robin Miles', titel: 'Show Me Love'));
    expect(v.soort, VondstSoort.bedoelJe);
    expect(v.lijkt.first.artist, startsWith('Robin S'));
  });

  test('een titel die niet helemaal klopt: het nummer van die artiest staat vooraan, niet achter acht anderen', () async {
    final anderen = [for (var i = 0; i < 9; i++) _t('Naam$i', 'Free from Desire', 500000 - i, 200)];
    final gala = _t('Gala', 'Freed From Desire', 900000, 213);
    final z = zoeker((q) => q.contains('Gala') ? [gala, ...anderen] : anderen);
    final v = await z.vind(const OpdrachtItem(artiest: 'Gala', titel: 'Free From Desire'));
    expect(v.soort, VondstSoort.bedoelJe);
    expect('${v.lijkt.first.artist} — ${v.lijkt.first.title}', 'Gala — Freed From Desire');
  });

  test('van deze artiest alleen live: dan ook wie de gewone heeft (Jimmy Somerville en The Communards)', () async {
    final z = zoeker((_) => [
          _t('The Communards', "Don't Leave Me This Way (with Sarah Jane Morris)", 700000, 271),
          _t('Jimmy Somerville', "Don't Leave Me This Way (Live)", 300000, 308),
          _t('Jimmy Somerville', "Don't Leave Me This Way (Live - Remastered 2026)", 100000, 412),
        ]);
    final v = await z.vind(const OpdrachtItem(artiest: 'Jimmy Somerville', titel: "Don't Leave Me This Way"));
    expect(v.soort, VondstSoort.kiesVersie);
    expect(v.lijkt.first.artist, 'The Communards');
  });

  test('het model twijfelde aan de naam: eerst vragen, ook al bestaat het', () async {
    final v = await opgenomen().vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane', zeker: false));
    expect(v.soort, VondstSoort.bedoelJe);
    expect(v.lijkt.single.title, 'Alane');
  });

  group('Geen artiest genoemd', () {
    test('duidelijk de bekendste: die', () async {
      final z = zoeker((_) => [_t('H:dn', 'Children', 603000), _t('Robert Miles', 'Children', 822000)]);
      final v = await z.vind(const OpdrachtItem(titel: 'Children'));
      expect(v.soort, VondstSoort.zeker);
      expect(v.keuze!.artiest, 'Robert Miles');
    });

    test('twee even bekende: van wie?', () async {
      final z = zoeker((_) => [_t('Rihanna', 'Stay', 958000), _t('The Kid LAROI', 'Stay', 944000)]);
      final v = await z.vind(const OpdrachtItem(titel: 'Stay'));
      expect(v.soort, VondstSoort.vanWie);
      expect([for (final t in v.lijkt) t.artist], ['Rihanna', 'The Kid LAROI']);
    });

    test('het model dacht aan een ander dan de bekendste: vragen, met de zijne vooraan', () async {
      final z = zoeker((_) => [_t('Don Toliver', 'Vogue', 975000), _t('Madonna', 'Vogue', 797000)]);
      final v = await z.vind(const OpdrachtItem(titel: 'Vogue', gok: 'Madonna'));
      expect(v.soort, VondstSoort.vanWie);
      expect(v.lijkt.first.artist, 'Madonna');
    });

    test('"de tiesto remix van adagio for strings" staat bij Tiësto zelf', () async {
      final z = zoeker((_) => [
            _t('Tiësto', 'Adagio For Strings', 664000, 440),
            _t('Stjepan Hauser', 'Adagio for Strings', 495000, 500),
          ]);
      final v = await z
          .vind(const OpdrachtItem(titel: 'Adagio for Strings', gok: 'Samuel Barber', versie: 'Tiësto remix'));
      expect(v.soort, VondstSoort.zeker);
      expect(v.keuze!.artiest, 'Tiësto');
    });
  });

  test('geen net is iets anders dan niet gevonden', () async {
    expect((await zoeker((_) => null, itunes: (_) => null).vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane'))).soort,
        VondstSoort.geenNet);
    expect((await zoeker((_) => const []).vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane'))).soort,
        VondstSoort.niets);
    final stuk = VersieZoeker(deezer: (_) => throw 'weg', itunes: (_) => throw 'weg');
    expect((await stuk.vind(const OpdrachtItem(artiest: 'Wes', titel: 'Alane'))).soort, VondstSoort.geenNet);
  });

  group('Een plaat', () {
    CatalogAlbumHit plaat(String titel, {String artiest = 'Michael Jackson', String soort = 'album', int id = 1}) =>
        CatalogAlbumHit(CatalogAlbum(id, titel, null, null, 9, soort), artiest);
    final hits = [
      plaat('Thriller 40', id: 2),
      plaat('Thriller', soort: 'single', id: 3),
      plaat('Thriller', id: 1),
      plaat('Thriller', artiest: 'Fall Out Boy Tribute', id: 4),
      plaat('Bad', id: 5),
    ];
    OpdrachtItem album(String titel, {String artiest = 'Michael Jackson', String versie = '', bool zeker = true}) =>
        OpdrachtItem(wat: OpdrachtWat.album, artiest: artiest, titel: titel, versie: versie, zeker: zeker);

    test('de plaat met precies die naam, en geen single of jubileumuitgave', () {
      expect(kiesAlbum(hits, album('thriller')).keuze!.album.id, 1);
      expect(kiesAlbum(hits, album('Thriller', versie: '40')).keuze!.album.id, 2);
    });

    test('bij twijfel kiezen', () {
      expect(kiesAlbum(hits, album('Thriller', zeker: false)).keuze, isNull);
      expect(kiesAlbum(hits, album('Thriller', artiest: '')).keuze, isNull, reason: 'twee artiesten');
      final weg = kiesAlbum(hits, album('Dangerous'));
      expect(weg.keuze, isNull);
      expect([for (final h in weg.mogelijk) h.album.id], [2, 1, 5, 3], reason: 'wat er wel van hem is');
      expect(kiesAlbum(const [], album('Thriller')).mogelijk, isEmpty);
    });
  });
}
