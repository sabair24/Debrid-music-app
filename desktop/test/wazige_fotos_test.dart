import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/ui/wazige_fotos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// De lijst "Wazige foto's" en de plekken waar je "Foto kiezen" opent (Saber, 19-12-2026).
Uint8List foto(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h), quality: 40));

void main() {
  const a = 'https://x.be/a.jpg', b = 'https://x.be/b.jpg', c = 'https://x.be/c.jpg', d = 'https://x.be/d.jpg';

  test('DE KERN: alleen te kleine, de kleinste eerst, en wat de pc niet heeft achteraan', () {
    final l = wazigeFotos([
      (naam: 'Goed', vak: metFoto(const {}, a)),
      (naam: 'Klein', vak: metFoto(const {}, b)),
      (naam: 'Kleinst', vak: metFoto(const {}, c)),
      (naam: 'Weg', vak: metFoto(const {}, d)),
      (naam: 'Zonder', vak: const {}),
      (naam: 'Twee', vak: metFoto(metFoto(const {}, a), b, plek: Fotoplek.staand)),
    ], {
      fotoHash(a): (2400, 2400),
      fotoHash(b): (400, 500),
      fotoHash(c): (283, 186),
    });
    expect([for (final f in l) f.naam], ['Kleinst', 'Klein', 'Twee', 'Weg']);
    expect(l[2].adres, b, reason: 'de slechtste van de twee');
    expect(l.last.maat, isNull);
  });

  group('het venster', () {
    late Directory map;
    late LibraryStore lib;
    final vroeger = FotoKast.vanWeb;
    setUp(() {
      map = Directory.systemTemp.createTempSync('dm_wazig_');
      lib = LibraryStore()..configDirOverride = map.path;
      FotoKast.vanWeb = (_) async => null;
      artiestFotoHaler = ArtiestFotoHaler(kast: lib.fotoKast);
    });
    tearDown(() {
      FotoKast.vanWeb = vroeger;
      artiestFotoHaler = ArtiestFotoHaler();
      try {
        map.deleteSync(recursive: true);
      } catch (_) {/* Windows houdt soms nog iets vast */}
    });

    Future<void> rust(WidgetTester t, [int n = 16]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> open(WidgetTester t, {Size scherm = const Size(1280, 900), FotoKiezer? kies}) async {
      t.view.physicalSize = scherm;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ChangeNotifierProvider<LibraryStore>.value(
        value: lib,
        child: MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: WazigeFotos(kies: kies))),
      ));
      await rust(t);
    }

    Future<void> vul(WidgetTester t) => t.runAsync(() async {
          for (final (wie, u, w, h) in [('Khaled', a, 300, 300), ('2 Be 3', b, 283, 186), ('NSYNC', c, 2400, 2400)]) {
            await lib.fotoKast().bewaar(fotoHash(u), foto(w, h));
            await lib.zetArtiestVak(wie, metFoto(const {}, u));
          }
        });

    testWidgets('na Bewaar en na Overslaan komt de volgende, sluiten stopt', (t) async {
      await vul(t);
      final gevraagd = <(String, String?)>[];
      final antwoord = <bool?>[false, true];
      await open(t, kies: (_, wie, {teller}) async {
        gevraagd.add((wie, teller));
        return antwoord.removeAt(0);
      });
      expect(find.text('Wazige foto\'s (2)'), findsOneWidget);
      expect(find.textContaining('283 × 186'), findsOneWidget);
      expect(find.text('NSYNC'), findsNothing, reason: 'die is scherp');
      await t.tap(find.byKey(const ValueKey('wazig-begin')));
      await rust(t);
      expect(gevraagd, [('2 Be 3', '1 van 2'), ('Khaled', '2 van 2')]);

      gevraagd.clear();
      antwoord.add(null);
      await t.tap(find.byKey(const ValueKey('wazig-begin')));
      await rust(t);
      expect(gevraagd, [('2 Be 3', '1 van 2')], reason: 'gesloten = klaar voor nu');
    });

    test('wie alleen als gast in je muziek zit, staat er met zijn naam zoals op de plaat', () async {
      lib.tracks.add(Track(
          path: '${map.path}/1.flac', title: 'Vertigo (feat. DJ McGroove)', artist: 'Pat Krimson', album: 'Vertigo', trackNo: 1,
          duration: const Duration(seconds: 200), isFlac: true, sizeBytes: 4096, sampleRate: 44100, bitsPerSample: 16));
      lib.rebuildAlbums();
      await lib.zetArtiestVak('dj mcgroove', metFoto(const {}, a));
      expect(lib.artiestenMetFoto().map((x) => x.naam), ['DJ McGroove']);
    });

    testWidgets('een vervangen foto is van de lijst af', (t) async {
      await vul(t);
      // Klaar gelegd vóór de tik: een echte schrijfactie kan niet binnen een andere wachtronde van de toets.
      await t.runAsync(() => lib.fotoKast().bewaar(fotoHash(d), foto(2400, 2400)));
      await open(t, kies: (_, wie, {teller}) async {
        await lib.zetArtiestVak(wie, metFoto(lib.artiestVak(wie), d));
        return true;
      });
      await t.tap(find.byKey(const ValueKey('wazig-Khaled')));
      await rust(t);
      expect(find.text('Wazige foto\'s (1)'), findsOneWidget);
      expect(find.text('Khaled'), findsNothing);
    });

    testWidgets('niets gemeten of alles scherp zegt dat', (t) async {
      await open(t);
      expect(find.textContaining('nog niet gemeten'), findsOneWidget);
    });

    for (final (naam, maat) in const [
      ('gsm', Size(411, 890)),
      ('gsm liggend', Size(890, 411)),
      ('iPad', Size(834, 1194)),
      ('pc', Size(2560, 1350)),
    ]) {
      testWidgets('past op $naam', (t) async {
        await vul(t);
        await open(t, scherm: maat);
        expect(find.byKey(const ValueKey('wazig-begin')), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  test('de plekken: lijst, menu van het nummer, de grote foto en Instellingen, en niets daarvan op de tv', () {
    final m = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(m, contains('onSecondaryTap: isTv ? null : (bij) => _artiestMenu(context, widget.name, widget.onTap, bij: bij),'));
    expect(m, contains('onLongPress: _isTouch && !isTv ? () => _artiestMenu(context, widget.name, widget.onTap) : null,'));
    expect(m, contains("if (!isTv) MenuRegel(Icons.account_box_outlined, 'Foto van de artiest…', () => kiesArtiestFoto(context, wie)),"));
    expect(m, contains("key: const ValueKey('kop-foto-kiezen'),\n                  onSecondaryTap: isTv ? null :"));
    expect(m, contains('if (!isTv) const WazigeFotosRegel(),'));
    expect(File('lib/ui/foto_kiezen.dart').readAsStringSync(), contains('if (isTv || artiest.trim().isEmpty) return null;'));
  });
}
