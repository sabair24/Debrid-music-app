import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/foto_op_pagina.dart';
import 'package:debridmusic/ui/foto_zoeken.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// "Zoek op Google" in "Foto kiezen" (Saber, 19-12-2026).
Uint8List foto(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h), quality: 40));

String uitslag({String adres = 'https://site.be/a.jpg', int w = 2000, int h = 1500, List<String> groter = const []}) =>
    jsonEncode({'adres': adres, 'w': w, 'h': h, 'groter': groter, 'pagina': 'https://www.google.com/search?q=x'});

void main() {
  test('het antwoord van de pagina, ook als het venster er nog eens aanhalingstekens om zet', () {
    final f = leesFotoOpPagina(uitslag())!;
    expect((f.adres, f.breedte, f.hoogte, f.pagina), ('https://site.be/a.jpg', 2000, 1500, 'https://www.google.com/search?q=x'));
    expect(leesFotoOpPagina(jsonEncode(uitslag())), f);
    for (final leeg in [null, '', '""', 'klein', 'null', '{', 12, '{"adres":"x"}']) {
      expect(leesFotoOpPagina(leeg), isNull, reason: '$leeg');
    }
  });

  test('geen adres op het eigen netwerk, ook niet als een pagina dat zegt', () {
    for (final u in ['http://192.168.0.1/a.jpg', 'http://localhost/a.jpg', 'file:///c:/a.jpg', 'data:image/png;base64,x']) {
      expect(leesFotoOpPagina(uitslag(adres: u)), isNull, reason: u);
    }
  });

  test('een miniatuur is geen foto, en wordt apart herkend', () {
    expect(alleenMiniatuur('klein'), isTrue);
    expect(alleenMiniatuur('"klein"'), isTrue);
    expect(alleenMiniatuur(''), isFalse);
    expect(alleenMiniatuur(uitslag()), isFalse);
  });

  test('het script zelf: de grootste op het scherm, zonder miniaturen en zonder wat buiten beeld staat', () async {
    // (adres, plek op het scherm, eigen maat); een pagina van 400 × 800.
    Map<String, Object> beeld(String u, List<int> plek, [int w = 1600, int h = 1200]) => {'src': u, 'r': plek, 'w': w, 'h': h};
    Future<Object?> kijk(List<Map<String, Object>> beelden) async {
      final js = '''
        const beelden = ${jsonEncode(beelden)}.map(b => ({src: b.src, complete: true, naturalWidth: b.w, naturalHeight: b.h, srcset: '',
          getBoundingClientRect: () => ({left: b.r[0], top: b.r[1], right: b.r[2], bottom: b.r[3]}), closest: () => null}));
        globalThis.window = {innerWidth: 400, innerHeight: 800};
        globalThis.document = {images: beelden, baseURI: 'https://www.google.com/'};
        globalThis.location = {href: 'https://www.google.com/search#x', hash: '#x'};
        globalThis.getComputedStyle = () => ({visibility: 'visible', opacity: '1'});
        process.stdout.write(String(eval(${jsonEncode(kZoekFotoOpPagina)})));''';
      final r = await Process.run('node', ['-e', js]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return r.stdout;
    }

    try {
      await Process.run('node', ['--version']);
    } on ProcessException {
      return markTestSkipped('node staat hier niet');
    }
    final groot = beeld('https://site.be/groot.jpg', [0, 100, 400, 400]);
    final klein = beeld('https://site.be/klein.jpg', [0, 420, 150, 560]);
    final buiten = beeld('https://site.be/onder.jpg', [0, 900, 400, 1500]);
    final mini = beeld('https://encrypted-tbn0.gstatic.com/x', [0, 0, 400, 800]);
    for (final volgorde in [[groot, klein, buiten, mini], [mini, buiten, klein, groot]]) {
      expect(leesFotoOpPagina(await kijk(volgorde))?.adres, 'https://site.be/groot.jpg');
    }
    expect(alleenMiniatuur(await kijk([mini])), isTrue);
    expect(await kijk([buiten]), '');
  });

  test('Google begint bij grote afbeeldingen, met de woorden erin', () {
    final u = googleAfbeeldingen('Beyoncé & Jay-Z');
    expect(u.host, 'www.google.com');
    expect(u.queryParameters, {'udm': '2', 'imgsz': 'l', 'q': 'Beyoncé & Jay-Z'});
    expect(googleAfbeeldingen('Aqua', staand: true).queryParameters, {'udm': '2', 'imgsz': 'l', 'imgar': 't', 'q': 'Aqua'});
  });

  test('een andere vorm houdt de woorden die je op de pagina zelf intikte', () {
    String q(String? nu, {bool staand = true}) =>
        googleAndereVorm(nu == null ? null : Uri.parse(nu), '3 Doors Down', staand: staand).queryParameters['q']!;
    expect(q('https://www.google.be/search?q=3+doors+down+band&udm=2'), '3 doors down band');
    expect(q(null), '3 Doors Down');
    expect(q('https://www.google.com/search?q=+'), '3 Doors Down');
    expect(q('https://www.site.be/zoek?q=schoenen'), '3 Doors Down', reason: 'je was op een andere site');
    expect(q('https://nepgoogle.com/search?q=x'), '3 Doors Down');
    expect(googleAndereVorm(null, 'Aqua', staand: false).queryParameters.containsKey('imgar'), isFalse);
  });

  testWidgets('de knop "Staand" past naast de titel op een smalle gsm, en wisselt', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final gekozen = <bool>[];
    for (final staand in [true, false]) {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () {}),
            title: const Text('Zoek een foto', style: TextStyle(fontSize: 16)),
            actions: [
              StaandKnop(staand: staand, wissel: gekozen.add),
              IconButton(icon: const Icon(Icons.close_rounded), onPressed: () {}),
            ],
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(find.byKey(const ValueKey('zoek-staand'))).left,
          greaterThan(t.getRect(find.text('Zoek een foto')).right));
      await t.tap(find.byKey(const ValueKey('zoek-staand')));
      await t.pumpAndSettle();
    }
    expect(gekozen, [false, true]);
  });

  group('de volle foto', () {
    test('DE KERN: de grootste van alle adressen die ervan bekend zijn', () async {
      final gevraagd = <(String, String?)>[];
      final f = leesFotoOpPagina(uitslag(w: 800, h: 600, groter: ['https://site.be/groot.jpg']))!;
      final r = await haalVolleFoto(f, web: (a, van) async {
        gevraagd.add((a, van));
        return a.endsWith('groot.jpg') ? foto(2400, 1800) : foto(800, 600);
      });
      expect(r!.adres, 'https://site.be/groot.jpg');
      expect(gevraagd, [('https://site.be/groot.jpg', 'https://www.google.com/')]);
    });

    test('een "grotere" die kleiner is, wint niet', () async {
      final f = leesFotoOpPagina(uitslag(groter: ['https://site.be/klein.jpg']))!;
      final r = await haalVolleFoto(f, web: (a, _) async => a.endsWith('klein.jpg') ? foto(300, 200) : foto(2000, 1500));
      expect(r!.adres, 'https://site.be/a.jpg');
      // Ook niet als ze later aan de beurt komt: de site geeft de app soms kleiner dan ze de pagina gaf.
      final drie = leesFotoOpPagina(uitslag(groter: ['https://site.be/link.jpg', 'https://site.be/srcset.jpg']))!;
      final beste = await haalVolleFoto(drie, web: (a, _) async => a.endsWith('link.jpg') ? foto(1200, 900) : foto(600, 450));
      expect(beste!.adres, 'https://site.be/link.jpg');
    });

    test('weigert de site de app, dan geeft de pagina hem; en anders niets', () async {
      final f = leesFotoOpPagina(uitslag())!;
      final b = foto(2000, 1500);
      expect((await haalVolleFoto(f, web: (_, __) async => null, uitPagina: (_) async => b))!.bytes, b);
      expect(await haalVolleFoto(f, web: (_, __) async => null, uitPagina: (_) async => null), isNull);
      final pagina = Uint8List.fromList(utf8.encode('<html>${'nee ' * 100}</html>'));
      expect(await haalVolleFoto(f, web: (_, __) async => pagina), isNull, reason: 'een webpagina is geen foto');
    });

    test('een grotere op het eigen netwerk wordt niet gevraagd', () async {
      final f = leesFotoOpPagina(uitslag(groter: ['http://192.168.0.1/groot.jpg']))!;
      final gevraagd = <String>[];
      await haalVolleFoto(f, web: (a, _) async {
        gevraagd.add(a);
        return foto(2000, 1500);
      });
      expect(gevraagd, ['https://site.be/a.jpg']);
    });
  });

  group('de balk', () {
    Future<void> toon(WidgetTester t, {FotoOpPagina? f, bool mini = false, bool bezig = false, String? fout, VoidCallback? ja, double breed = 360}) async {
      t.view.physicalSize = Size(breed, 400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(children: [
            const Spacer(),
            FotoZoekBalk(foto: f, miniatuur: mini, bezig: bezig, fout: fout, gebruik: ja ?? () {}),
          ]),
        ),
      ));
    }

    bool aan(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('zoek-gebruik'))).onPressed != null;

    testWidgets('altijd de maat en of dat genoeg is', (t) async {
      var keer = 0;
      await toon(t, f: leesFotoOpPagina(uitslag(w: 2357, h: 2560)), ja: () => keer++);
      expect(find.text('2357 × 2560'), findsOneWidget);
      expect(find.text('Haarscherp op al je schermen'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('zoek-gebruik')));
      expect(keer, 1);
      await toon(t, f: leesFotoOpPagina(uitslag(w: 300, h: 400)));
      expect(find.text('Te klein, wordt wazig'), findsOneWidget);
      expect(aan(t), isTrue, reason: 'toch kiezen mag');
    });

    testWidgets('niets open, alleen een miniatuur, bezig, en een fout', (t) async {
      await toon(t);
      expect(find.text('Tik op een foto om hem groot te zien.'), findsOneWidget);
      expect(aan(t), isFalse);
      await toon(t, mini: true);
      expect(find.text('Deze site geeft de foto alleen klein. Kies een andere.'), findsOneWidget);
      expect(aan(t), isFalse);
      await toon(t, f: leesFotoOpPagina(uitslag()), bezig: true);
      expect(aan(t), isFalse);
      await toon(t, f: leesFotoOpPagina(uitslag()), fout: 'Deze site geeft de foto niet aan de app. Kies een andere.', breed: 320);
      expect(find.byKey(const ValueKey('zoek-fout')), findsOneWidget);
      expect(aan(t), isTrue);
      expect(t.takeException(), isNull);
    });
  });
}
