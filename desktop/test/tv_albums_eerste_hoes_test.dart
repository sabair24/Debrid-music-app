/// Omlaag door Albums op de tv landt op de EERSTE hoes van een rij waar je nog niet was.
///
/// **Waarom.** Saber, 17-12-2026, met een foto van de Shield: *"als ik neerwaarts navigeer bij albums pakt hij nooit de
/// eerste album maar de derde of soms vierde."* Twee oorzaken na elkaar:
///
/// 1. De pagina heeft een [PageStorageKey] ('albumraster'), en de liggende rijen erin hadden er geen. Een lijst zonder
///    eigen sleutel bewaart en leest zijn plek onder die van zijn ouders: elke verse rij begon dus zo ver naar rechts als
///    de pagina naar beneden stond.
/// 2. [TvRij] koos de meest linkse GEBOUWDE hoes, ook een die links buiten beeld in voorraad stond.
library;

import 'dart:io';

import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/tv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// 26 letters met elk 14 platen: 26 rijen bij sorteren op artiest.
final _albums = [
  for (var l = 0; l < 26; l++)
    for (var i = 0; i < 14; i++)
      Album('Plaat $i', '${String.fromCharCode(65 + l)}rtiest $i', [
        Track(
            path: 'D:/m/$l-$i.flac',
            title: 'Nummer',
            artist: '${String.fromCharCode(65 + l)}rtiest $i',
            album: 'Plaat $i'),
      ]),
];

void main() {
  setUpAll(() => setAppDirForTest(Directory.systemTemp.createTempSync('dm_tvalbums_').path));
  setUp(() {
    setTvModeForTest(true);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    setTvModeForTest(false);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(960, 540);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider<LibraryStore>(
      create: (_) => LibraryStore(),
      child: MaterialApp(
        // Zoals in de app: het eigen focusverzoek, dat de lijst laat meeschuiven.
        builder: (_, kind) => FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvFocusZonderSprong),
          child: kind!,
        ),
        home: Scaffold(body: AlbumsGrid(albums: _albums, sort: AlbumSort.artiest)),
      ),
    ));
    await t.pumpAndSettle();
  }

  AlbumCard? kaart() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<AlbumCard>();
  String hoes() => '${kaart()?.album.artist}';

  Future<void> pijl(WidgetTester t, TraversalDirection r) async {
    final hier = FocusManager.instance.primaryFocus!;
    if (!tvPijlStap(hier, r)) tvSchuifVerder(hier, r);
    await t.pumpAndSettle();
  }

  void opDeEerste(WidgetTester t, String naam) => Focus.of(t.element(find
          .descendant(
              of: find.byWidgetPredicate((w) => w is AlbumCard && w.album.artist == naam),
              matching: find.byType(GestureDetector))
          .first))
      .requestFocus();

  testWidgets('DE KERN: tien rijen omlaag, en elke keer de eerste hoes', (t) async {
    await open(t);
    opDeEerste(t, 'Artiest 0');
    await t.pumpAndSettle();
    final geland = <String>[];
    for (var i = 0; i < 10; i++) {
      await pijl(t, TraversalDirection.down);
      geland.add(hoes());
    }
    expect(geland, [for (var i = 1; i <= 10; i++) '${String.fromCharCode(65 + i)}rtiest 0']);
  });

  testWidgets('ook vanaf de vijfde hoes van een rij', (t) async {
    await open(t);
    opDeEerste(t, 'Artiest 0');
    await t.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await pijl(t, TraversalDirection.right);
    }
    expect(hoes(), 'Artiest 4');
    await pijl(t, TraversalDirection.down);
    expect(hoes(), 'Brtiest 0');
  });

  testWidgets('DE GRENS: terug omhoog staat hij weer waar je in die rij was (Saber, 16-10-2026)', (t) async {
    await open(t);
    opDeEerste(t, 'Artiest 0');
    await t.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await pijl(t, TraversalDirection.right);
    }
    await pijl(t, TraversalDirection.down);
    await pijl(t, TraversalDirection.up);
    expect(hoes(), 'Artiest 3');
  });

  testWidgets('ook als je zo ver weg was dat de rij opnieuw gebouwd wordt', (t) async {
    await open(t);
    opDeEerste(t, 'Artiest 0');
    await t.pumpAndSettle();
    for (var i = 0; i < 8; i++) {
      await pijl(t, TraversalDirection.right);
    }
    expect(hoes(), 'Artiest 8');
    for (var i = 0; i < 6; i++) {
      await pijl(t, TraversalDirection.down);
    }
    expect(find.text('A', skipOffstage: false), findsNothing, reason: 'de eerste rij is echt weg');
    expect(hoes(), 'Grtiest 0');
    for (var i = 0; i < 6; i++) {
      await pijl(t, TraversalDirection.up);
    }
    expect(hoes(), 'Artiest 8');
  });
}
