/// De kaart onder "Zeg wat je wil horen" → Opdracht: wat er staat, en wat een tik doet.
library;

import 'dart:async';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/online.dart' show GeenBronOmdat, ZoekUitkomst;
import 'package:debridmusic/opdracht.dart';
import 'package:debridmusic/opdracht_werk.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/ui/opdracht_kaart.dart';
import 'package:debridmusic/versie_zoeker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'versie_gegevens.dart';

void main() {
  final standen = <String, JobStand>{};
  final jobs = ValueNotifier(0);
  final geopend = <String>[];
  var bestand = 'a.flac';

  OpdrachtWerk maak(List<OpdrachtItem> items) => OpdrachtWerk(
      OpdrachtDiensten(
        vind: VersieZoeker(
            deezer: (q) async => [
                  for (final o in opnames)
                    if (q.toLowerCase().contains(o.titel.toLowerCase())) ...o.deezer
                ],
            itunes: (q) async => [
                  for (final o in opnames)
                    if (q.toLowerCase().contains(o.titel.toLowerCase())) ...o.itunes
                ]).vind,
        zoekAlbums: (_) async => const [],
        albumNummers: (_) async => (null, const <CatalogTrack>[]),
        heb: (a, t, s) => t == 'Believe',
        zoekBron: (v, alle) async => [
          SoulseekFile(username: 'x', filename: bestand, size: 1, speed: 1, queueLength: 0, freeSlots: true)
        ],
        zoekAlbumBron: (_, __, ___) async => const [],
        lossless: (f) => f.filename.endsWith('.flac'),
        haal: ({required naam, required key, required zoek, authority}) async {
          try {
            await zoek();
          } on GeenBronOmdat catch (_) {
            return ZoekUitkomst.geenBron;
          }
          standen[key] = (status: 'downloading', voortgang: .43, detail: null);
          return ZoekUitkomst.gestart;
        },
        stop: (s) => standen.remove(s),
      ),
      Opdracht(OpdrachtActie.download, items: items));

  /// Het werk staat half in de nepklok (de beurt) en half in de echte: laat ze om beurten lopen.
  Future<void> rond(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await t.pump(const Duration(milliseconds: 1));
    }
  }

  Future<OpdrachtWerk> toon(WidgetTester t, List<OpdrachtItem> items, {Size maat = const Size(360, 780)}) async {
    standen.clear();
    geopend.clear();
    t.view.physicalSize = maat;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final werk = maak(items);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: OpdrachtKaart(
      werk: werk,
      jobs: jobs,
      jobVan: (s) => standen[s],
      proef: (s, a, ti, sec, al, f) => const Icon(Icons.hearing_rounded),
      speel: (a, ti) => ti == 'Believe' ? () => geopend.add('speel $ti') : null,
      openArtiest: (n) => geopend.add('artiest $n'),
      openAlbum: (h) => geopend.add('plaat'),
    )))));
    unawaited(werk.begin());
    await rond(t);
    return werk;
  }

  testWidgets('meteen bezig, met Stop, en de andere versies achter één tik', (t) async {
    final werk = await toon(t, const [OpdrachtItem(artiest: 'Wes', titel: 'Alane')]);
    expect(find.text('Downloaden… 43%'), findsOneWidget);
    expect(find.text("Todd Terry's Radio Mix"), findsNothing);

    await t.tap(find.textContaining('andere versies'));
    await t.pump();
    await t.ensureVisible(find.text("Todd Terry's Radio Mix"));
    await t.tap(find.text("Todd Terry's Radio Mix"));
    await rond(t);
    expect(werk.regels, hasLength(2), reason: 'de mix komt erbij, de gewone loopt door');
    expect(standen, hasLength(2));

    await t.ensureVisible(find.text('Stop').first);
    await t.tap(find.text('Stop').first);
    await t.pump();
    expect(find.text('Gestopt.'), findsOneWidget);
    expect(standen, hasLength(1));
  });

  testWidgets('klaar: de kaart volgt de download', (t) async {
    await toon(t, const [OpdrachtItem(artiest: 'Wes', titel: 'Alane')]);
    standen[standen.keys.single] = (status: 'done', voortgang: 1, detail: null);
    jobs.value++;
    await t.pump();
    expect(find.text('Klaar — in je bibliotheek.'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('een vraag: de mix die je kiest wordt gehaald', (t) async {
    final werk = await toon(t, const [OpdrachtItem(artiest: 'Wes', titel: 'Alane', versie: 'todd terry mix')]);
    expect(find.text('Welke versie bedoel je?'), findsOneWidget);
    expect(standen, isEmpty);
    await t.tap(find.text("Todd Terry's A Cappella"));
    await rond(t);
    expect(werk.regels.single.keuze!.etiket, "Todd Terry's A Cappella");
    expect(find.text('Downloaden… 43%'), findsOneWidget);
  });

  testWidgets('alleen mp3: Toch nemen of Laat maar', (t) async {
    bestand = 'a.mp3';
    addTearDown(() => bestand = 'a.flac');
    await toon(t, const [OpdrachtItem(artiest: 'Wes', titel: 'Alane')]);
    expect(find.textContaining('Alleen als mp3 gevonden'), findsOneWidget);
    expect(find.text('Toch nemen'), findsOneWidget);
    await t.tap(find.text('Laat maar'));
    await t.pump();
    expect(find.text('Gestopt.'), findsOneWidget);
  });

  testWidgets('wat je al hebt kun je spelen, en "alles van" gaat naar de artiest', (t) async {
    await toon(t, const [
      OpdrachtItem(artiest: 'Cher', titel: 'Believe'),
      OpdrachtItem(wat: OpdrachtWat.alles, artiest: 'Clouseau'),
    ]);
    await t.tap(find.text('Speel'));
    await t.tap(find.text('Open Clouseau'));
    expect(geopend, ['speel Believe', 'artiest Clouseau']);
  });

  for (final (naam, maat) in [
    ('gsm', const Size(360, 780)),
    ('gsm liggend', const Size(780, 360)),
    ('iPad', const Size(834, 1194)),
    ('pc', const Size(1920, 1080)),
  ]) {
    testWidgets('past op $naam', (t) async {
      await toon(t, const [
        OpdrachtItem(artiest: 'Wes', titel: 'Alane'),
        OpdrachtItem(artiest: 'Faithless', titel: 'Insomnia', versie: 'tiesto remix'),
      ], maat: maat);
      expect(t.takeException(), isNull);
      expect(find.textContaining('tiesto remix'), findsWidgets);
    });
  }
}
