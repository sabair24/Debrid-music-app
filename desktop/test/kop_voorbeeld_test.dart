/// Het voorbeeld in "Kop aanpassen" is de echte kop (Saber, 19-12-2026: "bij het aanpassen van de kop klopt de preview niet met
/// wat het moet worden"). Het rekende met een vast venster van 1440 breed; op een scherm van 2560 wordt de foto dan bijna twee
/// keer zo groot, en valt er onderaan veel meer weg dan je zag.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kopbewerker.dart';
import 'package:debridmusic/ui/kopfoto.dart';
import 'package:debridmusic/ui/tvkop.dart';
import 'package:debridmusic/ui/vlak.dart';

/// De verhouding van de foto van A-ha waarmee Saber het zag (3840 × 3157).
const _maat = Size(384, 316);
final _foto = Uint8List.fromList(img.encodePng(img.Image(width: 384, height: 316)));

/// Wat Saber voor A-ha op zijn pc had ingesteld.
const _aha = KopInstelling(fx: .301, fy: .236, zoom: .648, hoogte: 793);

/// De vensters van Saber: de maat, en het stuk achter de balk.
const _vensters = <String, (Size, double, KopScherm)>{
  'pc van 24 inch': (Size(2560, 1392), 64, KopScherm.pc),
  'Mac': (Size(1470, 900), 64, KopScherm.pc),
  'iPad liggend': (Size(1194, 834), 88, KopScherm.pc),
  'gsm dwars': (Size(890, 411), 0, KopScherm.pc),
  'iPad rechtop': (Size(834, 1194), 88, KopScherm.staand),
  'gsm': (Size(411, 890), 37, KopScherm.gsm),
};

Rect _fotoIn(WidgetTester t, Finder vak) {
  final foto = t.getRect(find.descendant(of: vak, matching: find.byType(Image)).first);
  final kader = t.getRect(vak);
  return foto.shift(-kader.topLeft);
}

typedef _Stand = ({Size vak, Rect foto, Rect naam});

Future<_Stand> _pagina(WidgetTester t, double balk, KopInstelling? i) async {
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
      ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
    ],
    child: MaterialApp(
      theme: ThemeData(fontFamily: 'Inter'),
      home: Material(
        child: ListView(children: [
          EditorialeKop(
            naam: 'A-HA',
            art: ArtistArt(backdropBytes: _foto),
            soort: 'Group · Norway',
            bibliotheek: '2 albums · 24 nummers · 1u 31m',
            genres: const ['Pop', 'Synth-pop'],
            groepen: const ['Magne Furuholmen', 'Morten Harket'],
            bovenBloed: balk,
            uitsnede: i,
            actions: [
              for (final l in ['Radio', 'Genoeg', 'Foto kiezen', 'Kop aanpassen'])
                GlasKnop(icoon: Icons.radio, label: l, onPressed: () {}),
            ],
          ),
        ]),
      ),
    ),
  ));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  final kop = find.descendant(of: find.byType(EditorialeKop), matching: find.byType(KopFoto));
  return (
    vak: t.getSize(kop),
    foto: _fotoIn(t, kop),
    naam: t.getRect(find.descendant(of: find.byType(EditorialeKop), matching: find.text('A-HA'))).shift(-t.getRect(kop).topLeft),
  );
}

Future<_Stand> _voorbeeld(WidgetTester t, KopScherm s, double balk, KopInstelling? i, {required double kopHoog}) async {
  final maat = t.view.physicalSize;
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Inter'),
    home: Scaffold(
      body: KopBewerker(
        key: UniqueKey(),
        naam: 'A-HA',
        beeld: _foto,
        huidig: {s: i},
        begin: s,
        bronMaat: _maat,
        hier: (maat: maat, balk: balk, inhoud: null),
        kopHoog: kopHoog,
        bewaar: (_, __) async {},
      ),
    ),
  ));
  await t.pump();
  final kader = find.byKey(const ValueKey('kop-foto'));
  final schaal = t.getSize(kader).width / maat.width;
  Rect terug(Rect r) => Rect.fromLTRB(r.left / schaal, r.top / schaal, r.right / schaal, r.bottom / schaal);
  return (
    vak: t.getSize(kader) / schaal,
    foto: terug(_fotoIn(t, kader)),
    naam: terug(t.getRect(find.descendant(of: kader, matching: find.text('A-HA'))).shift(-t.getRect(kader).topLeft)),
  );
}

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      inter.addFont(Future.value(ByteData.sublistView(File('fonts/Inter-$w.ttf').readAsBytesSync())));
    }
    await inter.load();
  });

  for (final MapEntry(key: naam, value: (maat, balk, scherm)) in _vensters.entries) {
    for (final (hoe, i) in [
      ('zoals de app hem kiest', null),
      ('met Sabers uitsnede', _aha),
      ('met een lage kop', const KopInstelling(fx: .4, fy: .3, zoom: 1.2, hoogte: 180)),
    ]) {
      testWidgets('op een $naam staat de foto $hoe in het voorbeeld precies zoals op de pagina', (t) async {
        t.view.physicalSize = maat;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final echt = await _pagina(t, balk, i);
        final beeld = await _voorbeeld(t, scherm, balk, i, kopHoog: echt.vak.height);
        expect(beeld.vak.height, closeTo(echt.vak.height, 1.5));
        expect(beeld.foto.left, closeTo(echt.foto.left, 3));
        expect(beeld.foto.top, closeTo(echt.foto.top, 3));
        expect(beeld.foto.width, closeTo(echt.foto.width, 3));
        expect(beeld.foto.height, closeTo(echt.foto.height, 3));
        // De naam dekt in het voorbeeld hetzelfde stuk van de foto af.
        expect(beeld.naam.left, closeTo(echt.naam.left, 6));
        expect(beeld.naam.bottom, closeTo(echt.naam.bottom, 30), reason: 'de onderkant van de naam');
      });
    }
  }
  // De tv apart: daar is het vak altijd 960 × 435 ([kopKader]), vergroot de app alle tekst, en staat de hele tekstkolom in het
  // voorbeeld, zodat je ziet of de artiest er vrij van staat.
  for (final (hoe, i) in [
    ('zoals de app hem kiest', null),
    ('met Sabers uitsnede', const KopInstelling(fx: .234, fy: .279, zoom: .468)),
  ]) {
    testWidgets('op een tv staan de foto $hoe en de tekst in het voorbeeld precies zoals op de pagina', (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() => setTvModeForTest(false));
      const TvFeiten feiten = (
        soort: 'Group · Norway',
        bibliotheek: '2 albums · 24 nummers · 1u 31m',
        genres: ['Pop', 'Synth-pop'],
        groepen: ['Magne Furuholmen', 'Morten Harket'],
        zijnLeden: true,
      );
      final teksten = ['A-HA', 'Group · Norway', '2 albums · 24 nummers · 1u 31m', 'Pop · Synth-pop', 'Leden', 'Morten Harket'];

      setTvModeForTest(true);
      t.view.physicalSize = const Size(960, 540);
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
          ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
        ],
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Inter'),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(960, 540), textScaler: TextScaler.linear(kTvTekstSchaal)),
            child: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: EditorialeKop(
                  naam: 'A-HA',
                  art: ArtistArt(backdropBytes: _foto),
                  soort: feiten.soort,
                  bibliotheek: feiten.bibliotheek,
                  genres: feiten.genres,
                  groepen: feiten.groepen,
                  zijnLeden: feiten.zijnLeden,
                  bovenBloed: 75,
                  uitsnede: i,
                  actions: [GlasKnop(icoon: Icons.radio, label: 'Radio', onPressed: () {})],
                ),
              ),
            ),
          ),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final kop = find.descendant(of: find.byType(EditorialeKop), matching: find.byType(KopFoto));
      expect(t.getSize(kop), const Size(960, 435));
      final foto = _fotoIn(t, kop);
      final echt = {for (final s in teksten) s: t.getRect(find.text(s))};

      setTvModeForTest(false);
      t.view.physicalSize = const Size(1400, 1000);
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: Scaffold(
          body: KopBewerker(
            naam: 'A-HA',
            beeld: _foto,
            huidig: {KopScherm.tv: i},
            begin: KopScherm.pc,
            bronMaat: _maat,
            feiten: feiten,
            bewaar: (_, __) async {},
          ),
        ),
      ));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kop-scherm-tv')));
      await t.pump();
      final kader = find.byKey(const ValueKey('kop-foto'));
      final schaal = t.getSize(kader).width / 960;
      void gelijk(Rect voorbeeld, Rect pagina, String wat) {
        expect(voorbeeld.left / schaal, closeTo(pagina.left, 3), reason: '$wat, links');
        expect(voorbeeld.top / schaal, closeTo(pagina.top, 3), reason: '$wat, boven');
        expect(voorbeeld.width / schaal, closeTo(pagina.width, 3), reason: '$wat, breed');
        expect(voorbeeld.height / schaal, closeTo(pagina.height, 3), reason: '$wat, hoog');
      }

      gelijk(_fotoIn(t, kader), foto, 'de foto');
      for (final s in teksten) {
        gelijk(t.getRect(find.descendant(of: kader, matching: find.text(s))).shift(-t.getRect(kader).topLeft), echt[s]!, s);
      }
    });
  }
}
