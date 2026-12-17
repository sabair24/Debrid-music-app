/// De strook boven de speler en de knoppen in de zoeklijst (Saber, 17-12-2026): "Strook boven de speler", "Enkel ⬇
/// rechts" en "Album halen, artiest openen".
library;

import 'dart:async';

import 'package:debridmusic/album_haal.dart';
import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/onderweg.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/opdracht_werk.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/onderweg_strook.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => setTvModeForTest(false));

  group('de strook', () {
    late Onderweg o;
    OnderwegNummer tik(String titel, {String? zone, TikKeuze keuze = TikKeuze.nu}) => o.begin(
        titel: titel,
        artiest: '3T',
        keuze: keuze,
        stand: () => (speelt: true, uitgespeeld: false, keuzes: 0),
        zoneNaam: () => zone);

    Future<void> bouw(WidgetTester t, {double breed = 360}) async {
      t.view.physicalSize = Size(breed, 400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Column(children: [
        const Expanded(child: SizedBox()),
        OnderwegStrook(
            onderweg: o, hoes: (_, maat) => SizedBox.square(dimension: maat), kleur: const Color(0xFF222222)),
        const SizedBox(height: 52),
      ]))));
    }

    setUp(() => o = Onderweg());

    for (final tv in [false, true]) {
      testWidgets('DE KERN: titel, balk en Stop; weg zodra het klinkt (${tv ? 'Shield' : 'gsm'})', (t) async {
        setTvModeForTest(tv);
        await bouw(t, breed: tv ? 960 : 360);
        expect(find.byKey(const ValueKey('onderweg-strook')), findsNothing);
        final n = tik('I Need You');
        await t.pump();
        expect(find.text('I Need You komt eraan', findRichText: true), findsOneWidget);
        expect(t.getSize(find.byKey(const ValueKey('onderweg-strook'))).height, strookHoogte);
        o.zetDeel(n, .4);
        await t.pump();
        expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, .4);
        o.klinkt(n);
        await t.pump();
        expect(find.byKey(const ValueKey('onderweg-strook')), findsNothing);
        expect(t.takeException(), isNull);
        o.weg(n);
      });
    }

    testWidgets('Stop breekt het halen af; met twee onderweg staat de laatste er, met +1', (t) async {
      await bouw(t);
      final a = tik('Alane', zone: 'Woonkamer');
      final b = tik('I Need You', keuze: TikKeuze.achteraan);
      var gestopt = 0;
      o.zetStop(b, () => gestopt++);
      await t.pump();
      expect(find.text('I Need You komt achteraan', findRichText: true), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      await t.tap(find.text('Stop'));
      await t.pump();
      expect(gestopt, 1);
      expect(find.text('Alane komt eraan op Woonkamer', findRichText: true), findsOneWidget);
      o
        ..weg(a)
        ..weg(b);
    });

    testWidgets('een lange titel past op een smalle gsm, en Stop is groot genoeg voor een vinger', (t) async {
      await bouw(t, breed: 320);
      final n = tik('I Gotta Feeling That This Title Is Really Far Too Long For Any Phone', zone: 'Slaapkamer boven');
      await t.pump();
      expect(t.takeException(), isNull);
      final stop = t.getSize(find.byType(TextButton));
      expect(stop.width, greaterThanOrEqualTo(48));
      expect(stop.height, greaterThanOrEqualTo(40));
      o.weg(n);
    });
  });

  group('⬇ bij een album', () {
    const h = CatalogAlbumHit(CatalogAlbum(7, 'Brotherhood', null, '1995', 3, 'album'), '3T');
    CatalogTrack nr(int i) => CatalogTrack(i, 'Nummer $i', '3T', 200, i);
    OpdrachtDiensten diensten(
            {required List<String> gehaald,
            required List<String> gestopt,
            int aantal = 3,
            Set<String> heb = const {},
            Future<void>? wacht}) =>
        OpdrachtDiensten(
          vind: (_) async => throw UnimplementedError(),
          zoekAlbums: (_) async => const [],
          albumNummers: (_) async {
            await wacht;
            return (h.album, [for (var i = 1; i <= aantal; i++) nr(i)]);
          },
          heb: (_, titel, __) => heb.contains(titel),
          zoekBron: (_, __) async => const [],
          zoekAlbumBron: (_, __, ___) async => const [],
          lossless: (_) => true,
          haal: ({required naam, required key, required zoek, authority}) async {
            gehaald.add(naam);
            return ZoekUitkomst.gestart;
          },
          stop: gestopt.add,
        );
    ({String? status, double deel}) bezig(String _) => (status: 'downloading', deel: .5);

    test('DE KERN: haalt meteen wat je nog niet hebt, ook bij meer dan 25 nummers', () async {
      final gehaald = <String>[], a = AlbumHalen();
      await a.haal(h, diensten(gehaald: gehaald, gestopt: [], aantal: 30, heb: {'Nummer 2'}));
      await Future<void>.delayed(Duration.zero);
      expect(gehaald, hasLength(29));
      expect(gehaald, isNot(contains('Nummer 2')));
      expect(a.staat(7, bezig), (stand: HaalStand.bezig, deel: .5));
    });

    test('heb je alles al, dan een vinkje en geen download', () async {
      final gehaald = <String>[], a = AlbumHalen();
      final uit = await a.haal(h, diensten(gehaald: gehaald, gestopt: [], heb: {'Nummer 1', 'Nummer 2', 'Nummer 3'}));
      expect(uit, RegelStand.alInHuis);
      expect(gehaald, isEmpty);
      expect(a.staat(7, bezig).stand, HaalStand.klaar);
    });

    test('DE KERN: Stop, ook terwijl hij de nummers nog opzoekt', () async {
      final gehaald = <String>[], gestopt = <String>[], a = AlbumHalen(), wacht = Completer<void>();
      final loopt = a.haal(h, diensten(gehaald: gehaald, gestopt: gestopt, wacht: wacht.future));
      await Future<void>.delayed(Duration.zero);
      expect(a.staat(7, bezig).stand, HaalStand.bezig);
      a.stop(7);
      wacht.complete();
      expect(await loopt, RegelStand.gestopt);
      expect(gehaald, isEmpty);
      // En tijdens het halen.
      await a.haal(h, diensten(gehaald: gehaald, gestopt: gestopt));
      await Future<void>.delayed(Duration.zero);
      a.stop(7);
      expect(gestopt, hasLength(3));
      expect(a.staat(7, bezig).stand, HaalStand.halen, reason: '⬇ staat er weer');
    });

    test('hoe ver: het gemiddelde; klaar als alles er is; "later" als er iets niet gevonden is', () {
      HaalStaat s(List<(String?, double)> l) => staatVanPlaat([for (final (st, d) in l) (status: st, deel: d)]);
      expect(s([('done', 1), ('downloading', .5), (null, 0), ('queued', 0)]), (stand: HaalStand.bezig, deel: .375));
      expect(s([('done', 1), ('upgrading', 1)]).stand, HaalStand.klaar);
      expect(s([('done', 1), ('later', 0)]).stand, HaalStand.later);
      expect(s([('done', 1), ('failed', 0)]).stand, HaalStand.later);
    });
  });
}
