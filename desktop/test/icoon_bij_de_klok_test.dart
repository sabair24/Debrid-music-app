// Het icoontje bij de klok (Saber, 20-12-2026: "Ja doe maar, en dan iets waar ik wel echt alles kan sluiten"), en licht
// zijn als niemand kijkt ("is het zo dat als enkel de (server) draait het heel licht is voor de pc?").
import 'dart:async';
import 'dart:io';

import 'package:debridmusic/achtergrondrust.dart';
import 'package:debridmusic/icoon_bij_de_klok.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/ui/afsluit_regel.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// De kant van Windows (windows/runner/flutter_window.cpp, `MaakIcoon`).
class _Windows {
  _Windows(this.kanaal) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanaal, (c) async {
      oproepen.add(c.method);
      if (stuk) throw PlatformException(code: 'stuk');
      switch (c.method) {
        case 'zet':
          return icoonLukt;
        case 'magVerbergen':
          return icoonLukt && !moetDicht;
        case 'meld':
          berichten.add(Map<String, String>.from(c.arguments as Map));
          return null;
        case 'ruimOp':
          return true;
      }
      return null;
    });
  }
  final MethodChannel kanaal;
  bool icoonLukt = true, moetDicht = false, stuk = false;
  final oproepen = <String>[];
  final berichten = <Map<String, String>>[];

  Future<void> kies(String wat) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(kanaal.name, kanaal.codec.encodeMethodCall(MethodCall(wat)), (_) {});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('het kruisje', () {
    late _Windows win;
    late IcoonBijDeKlok icoon;
    late List<String> gebeurd, regels;
    var uitgelegd = false;
    setUp(() {
      const kanaal = MethodChannel('debridmusic/icoon');
      win = _Windows(kanaal);
      gebeurd = [];
      regels = [];
      uitgelegd = false;
      icoon = IcoonBijDeKlok(
        verberg: () async => gebeurd.add('verberg'),
        toon: () async => gebeurd.add('toon'),
        sluitAf: () async => gebeurd.add('sluit af'),
        mini: () async => gebeurd.add('mini'),
        alUitgelegd: () => uitgelegd,
        onthoudUitleg: () => uitgelegd = true,
        log: regels.add,
      );
    });

    test('verbergt het venster, en de app draait door', () async {
      await icoon.start();
      expect(await icoon.naarDeKlok(), isTrue);
      expect(gebeurd, ['verberg']);
      expect(icoon.verborgen, isTrue);
    });

    test('de eerste keer zegt Windows waar hij gebleven is, daarna nooit meer', () async {
      await icoon.start();
      await icoon.naarDeKlok();
      await icoon.naarDeKlok();
      expect(win.berichten, hasLength(1));
      expect(win.berichten.single['titel'], kIcoonTitel);
      expect(win.berichten.single['tekst'], contains('rechtermuisknop'));
      expect(uitgelegd, isTrue);
    });

    test('de uitleg past in wat Windows toont', () {
      expect(kIcoonTitel.length, lessThan(64));
      expect(kIcoonUitleg.length, lessThan(256));
    });

    test('een update of Windows dat afsluit: niet verbergen, echt dicht', () async {
      await icoon.start();
      win.moetDicht = true;
      expect(await icoon.naarDeKlok(), isFalse);
      expect(gebeurd, isEmpty);
      expect(icoon.verborgen, isFalse);
    });

    test('nam Windows het icoontje niet aan, dan sluit het kruisje echt: er is geen weg terug', () async {
      win.icoonLukt = false;
      await icoon.start();
      expect(await icoon.naarDeKlok(), isFalse);
      expect(gebeurd, isEmpty);
      expect(regels.single, contains('nog niet bij de klok'));
    });

    test('antwoordt Windows niet, dan sluit het kruisje echt', () async {
      win.stuk = true;
      await icoon.start();
      expect(await icoon.naarDeKlok(), isFalse);
      expect(await icoon.ruimOp(), isFalse);
    });

    test('op het icoontje: openen opent, helemaal afsluiten sluit af', () async {
      await icoon.start();
      await win.kies('openen');
      expect(gebeurd, ['toon']);
      await win.kies('afsluiten');
      expect(gebeurd, ['toon', 'sluit af']);
      expect(regels.single, contains('helemaal afsluiten'));
    });

    test('op het icoontje: de mini-speler open of dicht', () async {
      await icoon.start();
      await win.kies('mini');
      expect(gebeurd, ['mini']);
    });

    test('weg bij de klok voor een herstart van de app', () async {
      await icoon.weg();
      expect(win.oproepen, ['weg']);
      expect(File('lib/main.dart').readAsStringSync(),
          contains('await afsluiten(library, soulseek);\n      await IcoonBijDeKlok.actief?.weg();'));
    });

    test('vraagt Windows terug te nemen wat stilligt', () async {
      expect(await icoon.ruimOp(), isTrue);
      expect(win.oproepen, ['ruimOp']);
    });

    test('het bericht blijft onthouden na een herstart', () {
      final s = AppSettings();
      expect(s.icoonUitgelegd, isFalse);
      final bron = File('lib/settings.dart').readAsStringSync();
      expect(bron, contains("'icoon_uitgelegd': icoonUitgelegd,"));
      expect(bron, contains("icoonUitgelegd = (m['icoon_uitgelegd'] ?? false) as bool;"));
    });
  });

  group('licht als niemand kijkt', () {
    test('een minuut weg: één keer vrijgeven', () {
      fakeAsync((t) {
        var keren = 0;
        final rust = Achtergrondrust(() async => keren++);
        rust.weg();
        t.elapse(const Duration(seconds: 59));
        expect(keren, 0);
        t.elapse(const Duration(seconds: 1));
        expect(keren, 1);
        // Verborgen én klein: Windows meldt het soms twee keer.
        rust.weg();
        t.elapse(const Duration(hours: 3));
        expect(keren, 1);
        rust
          ..terug()
          ..weg();
        t.elapse(kRustNa);
        expect(keren, 2);
      });
    });

    test('even minimaliseren geeft niets vrij', () {
      fakeAsync((t) {
        var keren = 0;
        final rust = Achtergrondrust(() async => keren++)..weg();
        t.elapse(const Duration(seconds: 40));
        rust.terug();
        t.elapse(const Duration(hours: 1));
        expect(keren, 0);
      });
    });

    test('de onzichtbare browser gaat dicht na tien minuten stilte, en nooit onder een vraag', () {
      fakeAsync((t) {
        var dicht = 0;
        final klok = Rustklok(kBrowserDichtNa, () async => dicht++);
        final lang = Completer<int>();
        int? antwoord;
        klok.tijdens(() => lang.future).then((v) => antwoord = v);
        // Een tweede vraag komt en gaat terwijl de eerste nog loopt.
        klok.tijdens(() async => 2);
        t.elapse(const Duration(hours: 1));
        expect(dicht, 0);
        lang.complete(7);
        t.flushMicrotasks();
        expect(antwoord, 7);
        t.elapse(const Duration(minutes: 9));
        expect(dicht, 0);
        // Nog een vraag: de tien minuten beginnen opnieuw.
        klok.tijdens(() async => 3);
        t.elapse(const Duration(minutes: 9));
        expect(dicht, 0);
        t.elapse(const Duration(minutes: 1));
        expect(dicht, 1);
      });
    });

    test('een vraag die misgaat laat de klok gewoon lopen', () {
      fakeAsync((t) {
        var dicht = 0;
        final klok = Rustklok(kBrowserDichtNa, () async => dicht++);
        klok.tijdens<int>(() async => throw StateError('stuk')).catchError((_) => 0);
        t.elapse(kBrowserDichtNa);
        expect(dicht, 1);
      });
    });
  });

  group('Instellingen', () {
    for (final (naam, maat, schaal) in [('pc', const Size(480, 400), 1.0), ('smal en groot', const Size(330, 500), 1.6)]) {
      testWidgets('helemaal afsluiten staat er, zegt wat het doet, en doet het ($naam)', (t) async {
        t.view.physicalSize = maat;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        var dicht = 0;
        await t.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: maat, textScaler: TextScaler.linear(schaal)),
            child: Scaffold(body: SingleChildScrollView(child: AfsluitRegel(sluitAf: () => dicht++))),
          ),
        ));
        expect(find.text('Helemaal afsluiten'), findsOneWidget);
        expect(find.textContaining('vinden je muziek dan niet meer'), findsOneWidget);
        final knop = find.byKey(const ValueKey('instelling-helemaal-afsluiten'));
        await t.ensureVisible(knop);
        await t.tap(knop);
        expect(dicht, 1);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('aangesloten', () {
    final main = File('lib/main.dart').readAsStringSync();
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();

    test('het kruisje vraagt eerst of het mag verbergen, en alleen de pc die de bron is heeft een icoontje', () {
      expect(main, contains('if (_bezig || (await IcoonBijDeKlok.actief?.naarDeKlok() ?? false)) return;\n    await sluitAf();'));
      final plek = main.indexOf('IcoonBijDeKlok.actief = IcoonBijDeKlok(');
      expect(plek, greaterThan(0));
      expect(main.substring(0, plek), contains('if (mode.owner && (Platform.isWindows || Platform.isLinux'));
      expect(main.substring(plek - 120, plek), contains('if (Platform.isWindows) {'));
    });

    test('een tweede start en het icoontje openen langs dezelfde weg', () {
      expect(RegExp(r'await _toonVenster\(\);').allMatches(main), hasLength(1));
      expect(main, contains('toon: _toonVenster,'));
    });

    test('de minuut loopt vanaf het weggaan en stopt bij het terugkomen', () {
      expect(main, contains('onHide: () {\n      rust?.weg();'));
      expect(main, contains('onShow: () {\n      rust?.terug();'));
      expect(main, contains('if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden) rust?.weg();'));
      // De hoezen van de bibliotheek blijven: gsm en tv krijgen ze van deze pc.
      final rust = main.substring(main.indexOf('Future<void> _rustOpDePc('));
      expect(rust.substring(0, rust.indexOf('\n}')), isNot(contains('geefHoezenVrij')));
    });

    test('alleen op Windows gaat de browser dicht: een gsm en iPad hebben geen curl', () {
      expect(main, contains('if (Platform.isWindows) RutrackerVenster.instantie.sluitNaRust(kBrowserDichtNa);'));
    });

    // Nagespeeld in een proefapp (20-12-2026): verborgen tekende Flutter door, 75 beelden per seconde, en dan komt ook
    // `onHide` nooit. En een klein én verborgen venster kwam leeg terug zolang de runner op WM_SHOWWINDOW wachtte.
    test('verborgen krijgt het tekenvlak maat nul, en dat kijkt naar wat echt zichtbaar is', () {
      expect(runner, contains('::IsWindowVisible(hwnd) != FALSE;'));
      expect(runner, contains('if (ooit_getoond_ && zichtbaar == verborgen_) {'));
      expect(runner, contains('const RECT vlak = verborgen_ ? RECT{} : GetClientArea();'));
      expect(runner, contains('if (message == WM_SIZE && verborgen_) {'));
    });

    test('de runner kent elk woord dat de app vraagt, en bouwt het icoontje mee', () {
      for (final wat in ['zet', 'magVerbergen', 'weg', 'meld', 'ruimOp']) {
        expect(runner, contains('wat == "$wat"'));
      }
      expect(runner, contains('zeg("openen")'));
      expect(runner, contains('zeg("afsluiten")'));
      expect(runner, contains('"debridmusic/icoon"'));
      expect(File('windows/runner/CMakeLists.txt').readAsStringSync(), contains('"icoon.cpp"'));
      // Een update en Windows dat afsluit sturen dit rechtstreeks; het kruisje nooit.
      expect(runner, contains('if (message == WM_CLOSE || message == WM_QUERYENDSESSION) {'));
      expect(runner, contains('\n    moet_dicht_ = true;'));
      // Het hoofdvenster is de eigenaar: anders telt Flutter twee vensters en meldt een update zich niet af.
      expect(File('windows/runner/icoon.cpp').readAsStringSync(), contains('WS_POPUP, 0, 0, 0, 0, hoofdvenster,'));
    });

    // 21-12-2026, 19:13: "TaskbarCreated" kwam terwijl het icoontje er nog stond. NIM_ADD weigerde, en de app dacht
    // twee uur dat er geen icoontje was: het kruisje sloot echt. Nagespeeld in een losse toets van icoon.cpp.
    test('een rondzendbericht maakt een icoontje dat er nog staat niet "weg"', () {
      final i = File('windows/runner/icoon.cpp')
          .readAsStringSync()
          .replaceAll('\r\n', '\n')
          .split('\n')
          .map((r) => r.replaceFirst(RegExp(r'//.*$'), ''))
          .join('\n');
      final zet = i.substring(i.indexOf('bool Icoon::Zet() {'), i.indexOf('void Icoon::Weg() {'));
      final kijk = zet.indexOf('if (::Shell_NotifyIconW(NIM_MODIFY, &g) != FALSE) {\n    staat_ = true;');
      expect(kijk, isNonNegative, reason: 'eerst kijken of het er staat, ook als wij denken van niet');
      expect(zet.indexOf('NIM_ADD'), greaterThan(kijk));
      final bericht = i.substring(i.indexOf('void Icoon::Bericht('), i.indexOf('LRESULT Icoon::Verwerk('));
      expect(bericht, isNot(contains('staat_ = false')));
      expect(bericht, contains('Zet();'));
    });
  });
}
