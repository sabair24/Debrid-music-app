// Wat Deezer overneemt nu Last.fm dicht is (verwant.dart; Saber, 23-12-2026: "Zonder Last.fm verder").
import 'dart:io';
import 'dart:math';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/recommend.dart';
import 'package:debridmusic/smaak.dart';
import 'package:debridmusic/smaak_overzicht.dart';
import 'package:debridmusic/verwant.dart';
import 'package:flutter_test/flutter_test.dart';

RecTrack _r(String a, String t) => RecTrack(a, t, null);
SmaakArtiest _a(String naam, {Sturing? v}) => (naam: naam, gewicht: 1.0, reden: '', sturing: v);
CatalogArtist _c(int id, String naam) => CatalogArtist(id, naam, null, 0);

void main() {
  group('nummers van verwante artiesten', () {
    // Gemeten op 23-12-2026: wie Deezer bij 2 Fabiola verwant vindt.
    const verwant = [(id: 1, naam: 'Milk Inc.'), (id: 2, naam: 'T-Spoon'), (id: 3, naam: 'X-Session')];

    test('DE KERN: één nummer per artiest, de meest verwante eerst, geen bewerkingen, en wie zwijgt valt weg', () async {
      final r = await verwanteNummers('2 Fabiola',
          bron: (a) async => (id: 9, naam: a, verwant: verwant),
          toppers: (id, naam, limit) async => switch (id) {
                1 => [_r('Milk Inc.', 'La Vache'), _r('Milk Inc.', 'Walk on Water')],
                2 => throw const SocketException('geen net'),
                _ => [_r('X-Session', 'On and On (Karaoke Version)'), _r('X-Session', 'On and On')],
              },
          toeval: Random(3));
      expect([for (final t in r) t.artist], ['Milk Inc.', 'X-Session']);
      expect(r.last.title, 'On and On');
    });

    test('nooit een bewerking, wat het toeval ook kiest', () async {
      for (final anders in ['On and On (Karaoke Version)', 'On and On (Live)', 'On and On (Instrumental)']) {
        for (var i = 0; i < 12; i++) {
          final r = await verwanteNummers('x',
              bron: (a) async => (id: 9, naam: a, verwant: [verwant.last]),
              toppers: (_, naam, _) async => [_r(naam, anders), _r(naam, 'On and On')],
              toeval: Random(i));
          expect(r.single.title, 'On and On', reason: '$anders, toeval $i');
        }
      }
    });

    test('een volgende keer geeft dezelfde artiest iets anders', () async {
      final titels = <String>{};
      for (var i = 0; i < 20; i++) {
        final r = await verwanteNummers('x',
            bron: (a) async => (id: 9, naam: a, verwant: [verwant.first]),
            toppers: (id, naam, limit) async => [for (var k = 0; k < limit; k++) _r(naam, 'Nummer $k')],
            toeval: Random(i));
        titels.add(r.single.title);
      }
      expect(titels.length, greaterThan(5));
    });

    test('Deezer kent hem niet: leeg, geen fout', () async {
      expect(await verwanteNummers('?', bron: (_) async => null, toppers: (_, _, _) async => const []), isEmpty);
    });
  });

  group('nieuwe artiesten voor jou', () {
    test('DE KERN: elke dag anderen uit je liefste, dezelfde dag dezelfde, en nooit wie je uitzette', () {
      final wie = [for (var i = 0; i < 60; i++) _a('A$i', v: i == 3 ? Sturing.niet : null)];
      final ma = smaakAnkers(wie, dag: DateTime(2026, 12, 21));
      expect(ma, hasLength(8));
      expect(smaakAnkers(wie, dag: DateTime(2026, 12, 21, 23)), ma);
      expect(smaakAnkers(wie, dag: DateTime(2026, 12, 22)), isNot(ma));
      for (var d = 1; d < 29; d++) {
        final op = smaakAnkers(wie, dag: DateTime(2027, 2, d));
        expect(op, isNot(contains('A3')));
        expect([for (final n in op) int.parse(n.substring(1))].every((n) => n <= 32), isTrue, reason: 'uit je liefste');
      }
    });

    test('wie bij meer van je artiesten terugkomt staat hoger; wie je hebt niet; met foto en nummer van Deezer', () {
      final r = nieuweArtiesten({
        'Janet Jackson': [_c(1, 'Whitney Houston'), _c(2, 'En Vogue'), _c(3, 'Brandy')],
        'TLC': [_c(4, 'SWV'), _c(2, 'En Vogue')],
      }, jouw: {'whitneyhouston', 'whitney houston'});
      expect(r.first.name, 'En Vogue');
      expect(r.first.id, 2);
      expect([for (final a in r) a.name], isNot(contains('Whitney Houston')));
    });
  });

  test('aangesloten: "Past" en de rondes in beide radio\'s, Start en de artiestpagina — zonder Last.fm-sleutel', () {
    final m = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect('verwantVan: (a, t) => _verwantPlekken('.allMatches(m).length, 2);
    expect('groen: bijvuller.groenRonde'.allMatches(m).length, 2);
    expect(m, contains('_zoekNieuweArtiesten(smaakAnkers(wie, dag: DateTime.now()), jouwArtiesten)'));
    expect(m, isNot(contains('_lastfmBron.vergelijkbaar(')));
    expect(m, isNot(contains('_lastfmBron.topNummers(')));
    expect(m, isNot(contains('_lastfmBron.luisteraars(')));
  });
}
