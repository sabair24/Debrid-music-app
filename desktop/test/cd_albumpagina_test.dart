/// De cd op de albumpagina komt uit de hoes als je hem aanwijst, of erop tikt.
///
/// Saber, 02-01-2027: *"ook in de album detail pagina als ik over de cd hover, mag de cd er uit komen, en bij gsm en ipad 1 maal op
/// tikken, uit, weer tikken weer in de hoes"*. Twee snelle tikken blijven de hoes omdraaien.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/ui/cd_uit_hoes.dart';
import 'package:debridmusic/ui/draaihoes.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'hulp_nu_speelt.dart';

final _hoes = img.encodeJpg(img.Image(width: 64, height: 64)..clear(img.ColorRgb8(150, 60, 40)));
Track _t(int nr) => Track(
    path: 'd/$nr.flac',
    title: 'Nummer $nr',
    artist: 'Dua Lipa',
    album: 'Dua Lipa',
    trackNo: nr,
    duration: const Duration(seconds: 213),
    isFlac: true,
    sizeBytes: 1,
    sampleRate: 44100,
    bitsPerSample: 16);
final _ander = Track(path: 'd/x.flac', title: 'Ander', artist: 'Usher', album: 'Here I Stand', isFlac: true, sizeBytes: 1);
final _plaat = Album('Dua Lipa', 'Dua Lipa', [_t(1), _t(2)])..embeddedCover = _hoes;

final _schijf = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_GetekendeSchijf');
final _mouw = find.descendant(of: find.byKey(const ValueKey('albumart-hoes')), matching: find.byType(RepaintBoundary)).first;

/// Vanuit het midden: gedraaid staat zijn hoek ergens anders.
Rect _cd(WidgetTester t) => Rect.fromCircle(center: t.getCenter(_schijf), radius: t.getSize(_schijf).width / 2);

/// Hoever de cd voorbij de rechterrand van de hoes steekt, als deel van wat er bij helemaal uit te zien is.
double _deelUit(WidgetTester t) {
  final art = t.widget<AlbumArt>(find.byType(AlbumArt).first), reis = t.getSize(find.byType(AlbumArt).first).width - art.size;
  return (_cd(t).left - t.getTopLeft(_mouw).dx) / reis;
}

Matcher get _uit => closeTo(1, .01);
Matcher get _in => lessThan(.3);

/// Hoe de cd gedraaid staat, in graden.
double _hoekVan(WidgetTester t) {
  final m = t.widget<Transform>(find.ancestor(of: _schijf, matching: find.byType(Transform)).first).transform.storage;
  return math.atan2(m[1], m[0]) * 180 / math.pi;
}

void main() {
  setUpAll(() async {
    setAppDirForTest(Directory.systemTemp.createTempSync('dm_cdpagina_').path);
    await laadLetters();
    zetArtiesten(['Dua Lipa', 'Usher']);
  });

  Future<void> pagina(WidgetTester t, Scherm s, {bool speelt = false}) async {
    TweeTikken.klokVoorToets = t.binding.clock.now;
    addTearDown(() => TweeTikken.klokVoorToets = DateTime.now);
    await toonOp(t, s,
        kind: AlbumDetailPage(album: _plaat), track: speelt ? _plaat.tracks.first : _ander, speler: NepSpeler()..playing = speelt);
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> even(WidgetTester t, [int ms = 1200]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  for (final s in [Scherm.gsm, Scherm.gsmSmal, Scherm.gsmLiggend, Scherm.ipadStaand, Scherm.ipadLiggend]) {
    group(s.naam, () {
      testWidgets('een tik haalt de cd eruit, nog een tik stopt hem terug', (t) async {
        await pagina(t, s);
        expect(_deelUit(t), _in);
        await t.tap(_mouw);
        await t.pump();
        await even(t, 150);
        expect(_deelUit(t), greaterThan(.4), reason: 'hij komt meteen, zonder op een tweede tik te wachten');
        await even(t);
        expect(_deelUit(t), _uit);
        await t.tap(_mouw);
        await even(t);
        expect(_deelUit(t), _in);
        await ruimSchermOp(t);
      });

      testWidgets('ook op de cd zelf tikken stopt hem terug', (t) async {
        await pagina(t, s);
        await t.tap(_mouw);
        await even(t);
        final hoes = t.getRect(_mouw), cd = _cd(t);
        await t.tapAt(Offset((hoes.right + cd.right) / 2, cd.center.dy));
        await even(t);
        expect(_deelUit(t), _in);
        await ruimSchermOp(t);
      });

      testWidgets('twee snelle tikken draaien de hoes om en laten de cd zoals hij was', (t) async {
        await pagina(t, s);
        final draai = t.widget<DraaiHoes>(find.byType(DraaiHoes).first).controller;
        for (final (na, hoe) in [(1, _in), (2, _uit)]) {
          await t.tap(_mouw);
          await t.pump(const Duration(milliseconds: 90));
          await t.tap(_mouw);
          await even(t);
          expect(draai.wiebels, na, reason: 'zonder achterkant wiebelt hij');
          expect(_deelUit(t), hoe);
          if (na == 1) {
            await t.tap(_mouw);
            await even(t);
          }
        }
        await ruimSchermOp(t);
      });

      testWidgets('speelt het album, dan stopt een tik de draaiende cd in de hoes, en haalt de volgende hem eruit', (t) async {
        await pagina(t, s, speelt: true);
        await even(t);
        expect(_deelUit(t), _uit);
        expect(t.widget<AlbumArt>(find.byType(AlbumArt).first).playing, isTrue);
        await t.tap(_mouw);
        await even(t);
        expect(_deelUit(t), _in);
        await t.tap(_mouw);
        await even(t);
        expect(_deelUit(t), _uit);
        expect(t.widget<AlbumArt>(find.byType(AlbumArt).first).playing, isTrue);
        await ruimSchermOp(t);
      });
    });
  }

  testWidgets('naast de hoes tikken, of de pagina verschuiven, doet niets', (t) async {
    await pagina(t, Scherm.gsm);
    await t.tapAt(t.getRect(_mouw).centerLeft - const Offset(12, 0));
    await even(t);
    expect(_deelUit(t), _in);
    await t.drag(_mouw, const Offset(0, -60));
    await even(t);
    expect(_deelUit(t), _in);
    await ruimSchermOp(t);
  });

  for (final s in [Scherm.pc, Scherm.mac]) {
    group('${s.naam}, met de muis', () {
      Future<TestGesture> muis(WidgetTester t) async {
        final g = await t.createGesture(kind: PointerDeviceKind.mouse);
        await g.addPointer(location: const Offset(700, 700));
        addTearDown(g.removePointer);
        await t.pump();
        return g;
      }

      testWidgets('aanwijzen haalt de cd eruit, weggaan stopt hem terug', (t) async {
        await pagina(t, s);
        final g = await muis(t);
        await g.moveTo(t.getRect(_mouw).center);
        await even(t);
        expect(_deelUit(t), _uit);
        // Van de hoes naar de cd: dat is nog altijd dezelfde plaat.
        await g.moveTo(_cd(t).centerRight - const Offset(8, 0));
        await even(t);
        expect(_deelUit(t), _uit);
        await g.moveTo(const Offset(700, 700));
        await even(t);
        expect(_deelUit(t), _in);
        await ruimSchermOp(t);
      });

      testWidgets('ook het randje cd aanwijzen is genoeg, de lege plek ernaast niet', (t) async {
        await pagina(t, s);
        final g = await muis(t);
        await g.moveTo(t.getRect(_mouw).centerLeft - const Offset(20, 0));
        await even(t);
        expect(_deelUit(t), _in);
        await g.moveTo(const Offset(700, 700));
        await g.moveTo(t.getRect(_mouw).centerRight + const Offset(5, 0));
        await even(t);
        expect(_deelUit(t), _uit);
        await ruimSchermOp(t);
      });

      testWidgets('een klik verandert niets, een dubbele klik draait de hoes om', (t) async {
        await pagina(t, s);
        final draai = t.widget<DraaiHoes>(find.byType(DraaiHoes).first).controller, g = await muis(t);
        await g.moveTo(t.getRect(_mouw).center);
        await even(t);
        await g.down(t.getRect(_mouw).center);
        await g.up();
        await even(t);
        expect(_deelUit(t), _uit);
        expect(draai.wiebels, 0);
        for (var i = 0; i < 2; i++) {
          await g.down(t.getRect(_mouw).center);
          await g.up();
          await t.pump(const Duration(milliseconds: 60));
        }
        await even(t);
        expect(_deelUit(t), _uit);
        expect(draai.wiebels, 1);
        await ruimSchermOp(t);
      });
    });
  }

  testWidgets('op de tv blijft alles zoals het was', (t) async {
    await pagina(t, Scherm.shield);
    expect(find.byType(CdUitHoes), findsNothing);
    await ruimSchermOp(t);
  });

  group('los', () {
    Widget los(DraaiHoesController draai, {bool speelt = false}) => MaterialApp(
          home: Center(
            child: CdUitHoes(
              maat: 200,
              reis: 100,
              plek: (x) => hoesEnSchijfX(x, reis: 100),
              speelt: speelt,
              draai: draai,
              onDubbel: () => draai.draai(heeftAchterkant: true),
              bouw: (uit) => SizedBox(width: 300, height: 200, child: Text(uit ? 'eruit' : 'erin')),
            ),
          ),
        );

    testWidgets('ligt de achterkant voor, dan haalt een tik er geen cd achter vandaan', (t) async {
      TweeTikken.klokVoorToets = t.binding.clock.now;
      addTearDown(() => TweeTikken.klokVoorToets = DateTime.now);
      final draai = DraaiHoesController();
      addTearDown(draai.dispose);
      await t.pumpWidget(los(draai));
      draai.draai(heeftAchterkant: true);
      await t.tap(find.text('erin'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('erin'), findsOneWidget);
    });

    testWidgets('begint of stopt de muziek, dan telt wat je eerder tikte niet meer', (t) async {
      TweeTikken.klokVoorToets = t.binding.clock.now;
      addTearDown(() => TweeTikken.klokVoorToets = DateTime.now);
      final draai = DraaiHoesController();
      addTearDown(draai.dispose);
      await t.pumpWidget(los(draai, speelt: true));
      await t.tap(find.text('eruit'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('erin'), findsOneWidget);
      await t.pumpWidget(los(draai));
      await t.pumpWidget(los(draai, speelt: true));
      expect(find.text('eruit'), findsOneWidget);
      await t.pumpWidget(los(draai));
      expect(find.text('erin'), findsOneWidget);
    });

    testWidgets('een klik met de muis is geen tik: niet tijdens het spelen, en niet na een vinger (iPad met trackpad)', (t) async {
      TweeTikken.klokVoorToets = t.binding.clock.now;
      addTearDown(() => TweeTikken.klokVoorToets = DateTime.now);
      final draai = DraaiHoesController();
      addTearDown(draai.dispose);
      Future<void> klik() async {
        await t.tap(find.byType(CdUitHoes), kind: PointerDeviceKind.mouse);
        await t.pump(const Duration(milliseconds: 60));
      }

      await t.pumpWidget(los(draai, speelt: true));
      await klik();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('eruit'), findsOneWidget);

      await t.pumpWidget(los(draai));
      await t.tap(find.text('erin'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('eruit'), findsOneWidget);
      await klik();
      await klik();
      expect(draai.omgedraaid, isTrue);
      expect(find.text('eruit'), findsOneWidget, reason: 'de dubbele klik neemt de tik van daarnet niet terug');
    });
  });

  // De kwartslag hoort bij het uitschuiven met de hand. Hij verviel in één beeld zodra je wegging of op Afspelen drukte.
  testWidgets('de cd verspringt nooit: niet bij weggaan, niet bij Afspelen, niet bij pauze', (t) async {
    Widget bouw({bool uit = false, bool speelt = false}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
            ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
          ],
          child: MaterialApp(
              home: Center(
                  child: AlbumArt(
                      artist: 'A', album: 'B', identity: 'ab', size: 200, fallback: _hoes, uitgeschoven: uit, playing: speelt))),
        );
    await t.pumpWidget(bouw());
    await t.pump(const Duration(seconds: 1));
    var vorig = _hoekVan(t), grootste = 0.0, gedraaid = 0.0;
    Future<void> volg(String wat, {bool uit = false, bool speelt = false}) async {
      await t.pumpWidget(bouw(uit: uit, speelt: speelt));
      for (var i = 0; i < 70; i++) {
        final nu = _hoekVan(t), stap = ((nu - vorig + 540) % 360 - 180).abs();
        expect(stap, lessThan(12), reason: '$wat, beeld $i: $stap° in één beeld');
        grootste = math.max(grootste, stap);
        gedraaid += stap;
        vorig = nu;
        await t.pump(const Duration(milliseconds: 16));
      }
    }

    await volg('eruit', uit: true);
    expect(gedraaid, closeTo(90, 1), reason: 'een kwartslag, zoals met de hand');
    await volg('terug');
    await volg('weer eruit', uit: true);
    await volg('Afspelen terwijl hij eruit is', speelt: true);
    await volg('pauze met de muis erop', uit: true);
    await volg('en weg');
    await volg('eruit na het spelen', uit: true);
    await volg('en terug');
    expect(grootste, greaterThan(.5));
  });
}
