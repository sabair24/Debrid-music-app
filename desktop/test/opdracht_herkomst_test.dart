// Waar een opdracht vandaan komt. Oudejaarsnacht 2026: de Shield kreeg om 01:25 pauze van de gsm en om 01:26 "volgende" van
// de iPad, en "er heeft nochtans niemand op iets geklikt". zones.log zei niet hoe die opdrachten begonnen.
import 'dart:io';

import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/now_playing.dart';
import 'package:debridmusic/opdracht_herkomst.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'now_playing_test.dart' show FakePlayer;

class _Speler extends FakePlayer {
  final kanten = <Opdrachtkant>[];
  @override
  void speelAf() => kanten.add(kantNu);
  @override
  void pauzeer() => kanten.add(kantNu);
  @override
  Future<void> next() async => kanten.add(kantNu);
  @override
  Future<void> prev() async => kanten.add(kantNu);
  @override
  void seek(Duration d) => kanten.add(kantNu);
}

void main() {
  group('de regel', () {
    var nu = DateTime(2027, 1, 1, 2, 4, 31);
    late Opdrachtherkomst h;
    setUp(() {
      nu = DateTime(2027, 1, 1, 2, 4, 31);
      h = Opdrachtherkomst(klok: () => nu);
    });

    test('DE KERN: een tik op het scherm is te onderscheiden van niemand', () {
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, niet aangeraakt');
      h.aanraking(const PointerDownEvent());
      nu = nu.add(const Duration(milliseconds: 80));
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, aangeraakt 80 ms geleden');
      nu = nu.add(const Duration(minutes: 28));
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, aangeraakt 1680 s geleden');
    });

    test('met de muis, en een vinger die los komt telt ook', () {
      h.aanraking(const PointerDownEvent(kind: PointerDeviceKind.mouse));
      nu = nu.add(const Duration(seconds: 3));
      h.aanraking(const PointerUpEvent(kind: PointerDeviceKind.mouse));
      nu = nu.add(const Duration(milliseconds: 5));
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, aangeraakt (mouse) 5 ms geleden');
    });

    test('over het scherm bewegen zonder te drukken is geen aanraking', () {
      h.aanraking(const PointerHoverEvent(kind: PointerDeviceKind.mouse));
      expect(h.regel(), 'scherm, app onbekend, niet aangeraakt');
    });

    test('een toets: spatie met naam, een letter zonder', () {
      KeyDownEvent druk(PhysicalKeyboardKey p, LogicalKeyboardKey l) =>
          KeyDownEvent(physicalKey: p, logicalKey: l, timeStamp: Duration.zero);
      expect(h.toets(druk(PhysicalKeyboardKey.space, LogicalKeyboardKey.space)), isFalse, reason: 'nooit inslikken');
      nu = nu.add(const Duration(milliseconds: 20));
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, niet aangeraakt, toets spatie 20 ms geleden');
      h.toets(druk(PhysicalKeyboardKey.keyQ, LogicalKeyboardKey.keyQ));
      expect(h.regel(staat: AppLifecycleState.resumed), 'scherm, app open, niet aangeraakt, toets 0 ms geleden');
    });

    test('de app in je broekzak: van de widget of een mediaknop', () async {
      expect(vanKant(Opdrachtkant.widget, () => h.regel(staat: AppLifecycleState.paused)), startsWith('widget, app dicht'));
      // Een opdracht wacht soms eerst op iets, en weet daarna nog waar ze vandaan kwam.
      final later = await vanKant(Opdrachtkant.mediaknop, () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return h.regel(staat: AppLifecycleState.hidden);
      });
      expect(later, startsWith('mediaknop (vergrendelscherm, melding of oortjes), app dicht'));
      expect(kantNu, Opdrachtkant.scherm);
    });
  });

  testWidgets('een echte tik op het scherm wordt gemerkt', (t) async {
    final h = Opdrachtherkomst()..start();
    await t.pumpWidget(const SizedBox.expand());
    expect(h.regel(), contains('niet aangeraakt'));
    await t.tapAt(const Offset(10, 10));
    expect(h.regel(), isNot(contains('niet aangeraakt')));
  });

  test('elke knop van buiten de app heet een mediaknop', () async {
    final s = _Speler();
    final h = NowPlayingHandler(s, null);
    await h.play();
    await h.pause();
    await h.skipToNext();
    await h.skipToPrevious();
    await h.seek(const Duration(seconds: 1));
    await h.stop();
    expect(s.kanten, List.filled(6, Opdrachtkant.mediaknop));
  });

  group('voor het logboek', () {
    test('een ouder toestel stuurt niets mee', () {
      expect(hoeVoorLog(null), '');
      expect(hoeVoorLog(7), '');
      expect(hoeVoorLog('  '), '');
    });
    test('één korte regel, wat er ook binnenkomt', () {
      expect(hoeVoorLog('widget'), ' · widget');
      expect(hoeVoorLog('a\nopdracht stop\tb'), ' · a opdracht stop b');
      expect(hoeVoorLog('x' * 500).length, lessThanOrEqualTo(165));
    });

    test('de pc zet het in zones.log', () async {
      HttpOverrides.global = null; // de schermtoets hierboven laat elk verzoek 400 geven
      final map = Directory.systemTemp.createTempSync('dm_herkomst_');
      final server = LanServer(
        library: LibraryStore()
          ..configDirOverride = map.path
          ..rootPath = map.path,
        token: 'sleutel',
        state: LanStateStore(File('${map.path}/state.json')),
        pairing: PairingStore(),
        port: 0,
      );
      expect(await server.start(), isNull);
      final c = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'));
      try {
        await c.ask('/api/zone/cmd', {'zone': 'dev:tv', 'id': '1', 'cmd': 'pause', 'hoe': 'widget, app dicht'});
      } catch (_) {
        // Er hangt geen tv aan de lijn; de regel staat er dan al.
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final log = File('${map.path}/zones.log').readAsStringSync();
      expect(log, contains('opdracht pause → dev:tv  (van '));
      expect(log, contains(' · widget, app dicht)'));
      c.close();
      await server.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      map.deleteSync(recursive: true);
    });
  });

  test('main stuurt het mee met elke opdracht voor een zone', () {
    final bron = File('lib/main.dart').readAsStringSync();
    expect(bron, contains("'hoe': herkomst.regel(staat: WidgetsBinding.instance.lifecycleState),"));
    expect(bron, contains('herkomst.start();'));
  });
}
