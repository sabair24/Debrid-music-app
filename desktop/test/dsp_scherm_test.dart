// Speaker & Room DSP op het scherm (Saber, 07-12-2026): het blad, de snelknop en de regel in Instellingen passen op
// elk scherm (gsm staand en liggend, iPad, pc 24"), en wat je aanraakt komt in de winkel terecht.
import 'dart:io';

import 'package:debridmusic/dsp.dart';
import 'package:debridmusic/dsp_scherm.dart';
import 'package:debridmusic/dsp_winkel.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/tv.dart' show setTvModeForTest;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show AudioDevice;

class _Speler implements PlayerStore {
  @override
  List<AudioDevice> get uitgangen => const [
        AudioDevice('auto', 'Autoselect device'),
        AudioDevice('wasapi/{kef}', 'Luidsprekers (KEF LS50 Wireless II, optisch)'),
        AudioDevice('wasapi/{hdmi}', 'LG TV (NVIDIA High Definition Audio)'),
      ];
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const _schermen = <(String, Size)>[
  ('smalle telefoon 360', Size(360, 780)),
  ('gsm staand 411', Size(411, 915)),
  ('gsm liggend 915×411', Size(915, 411)),
  ('iPad 1024×1366', Size(1024, 1366)),
  ('pc 24" 1920×1080', Size(1920, 1080)),
];

void main() {
  late Directory map;
  late DspWinkel dsp;
  final speler = _Speler();

  setUp(() {
    map = Directory.systemTemp.createTempSync('dsp_scherm_');
    dsp = DspWinkel(bestand: File('${map.path}${Platform.pathSeparator}dsp.json'));
    DspWinkel.huidige = dsp;
    DspWinkel.speakers = () async => [
          (id: 'uuid:move', naam: 'Sonos Move', soort: 'sonos'),
          (id: 'kef:1729d5', naam: 'LS50 Wireless II', soort: 'kef'),
          (id: 'shield:192.168.0.238', naam: 'Shield', soort: 'shield'),
        ];
    DspWinkel.sonosLees = (id) async => (bas: 1, treble: 0, loudness: true);
    DspWinkel.sonosZet = (id, {bas, treble, loudness}) async =>
        (bas: bas ?? 1, treble: treble ?? 0, loudness: loudness ?? true);
    DspWinkel.kefLees = (id) async => (desk: true, deskDb: -3.0, wall: true, wallDb: -2.0);
  });

  tearDown(() {
    DspWinkel.huidige = null;
    DspWinkel.speakers = null;
    DspWinkel.sonosLees = null;
    DspWinkel.sonosZet = null;
    DspWinkel.kefLees = null;
    dsp.dispose();
    // Het uitgestelde bewaren kan het bestand nog open hebben (de toetsklok draait niet echt): de map ruimt de
    // toetsloper zelf op.
    try {
      map.deleteSync(recursive: true);
    } on FileSystemException catch (_) {}
  });

  // De lijst bouwt alleen wat in beeld is: wat verder naar onder staat, eerst in beeld scrollen.
  Future<void> zie(WidgetTester t, String sleutel) async {
    await t.scrollUntilVisible(find.byKey(ValueKey(sleutel)), 250, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(ValueKey(sleutel)), findsOneWidget);
  }

  Future<void> scrolHelemaal(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.drag(find.byType(ListView).first, const Offset(0, -700));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  }

  for (final (naam, maat) in _schermen) {
    testWidgets('het blad past, van boven tot onder — $naam', (t) async {
      await t.binding.setSurfaceSize(maat);
      addTearDown(() => t.binding.setSurfaceSize(null));
      dsp.koppel('uit:auto', 'kef_bureau');
      await t.pumpWidget(MaterialApp(home: DspScherm(dsp: dsp, speler: speler)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Speaker & Room DSP'), findsOneWidget);
      // KEF-bureau op een uitgang terwijl de KEF zelf desk en wall aan heeft: de waarschuwing.
      await zie(t, 'dsp-kef-waarschuwing');
      await zie(t, 'dsp-curve');
      await scrolHelemaal(t);
      expect(find.byKey(const ValueKey('dsp-band4')), findsOneWidget);
    });

    testWidgets('de Sonos-kaart en de snelknop passen — $naam', (t) async {
      await t.binding.setSurfaceSize(maat);
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: DspScherm(dsp: dsp, speler: speler, begin: speakerSleutel('uuid:move'))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await zie(t, 'dsp-sonos');
      await zie(t, 'dsp-sonos-bas');
      await zie(t, 'dsp-sonos-treble');
      expect(find.byKey(const ValueKey('dsp-profiel')), findsNothing, reason: 'een Sonos krijgt geen profiel');

      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [DspSnelknop(speler: speler)]),
          body: DspInstellingRegel(speler: speler),
        ),
      ));
      await t.tap(find.byKey(const ValueKey('dsp-snelknop')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('dsp-snel-bypass')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('dsp-snel-amp_passief')));
      await t.pumpAndSettle();
      expect(dsp.profielVoor('uit:auto').id, 'amp_passief');
    });
  }

  testWidgets('op een tv: omlaag op de preamp gaat verder en verzet hem niet, links wel', (t) async {
    setTvModeForTest(true);
    addTearDown(() => setTvModeForTest(false));
    await t.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: DspScherm(dsp: dsp, speler: speler)));
    await t.pumpAndSettle();
    await zie(t, 'dsp-preamp');
    double preamp() => t.widget<Slider>(find.byKey(const ValueKey('dsp-preamp'))).value;
    final voor = preamp();
    FocusNode van(String sleutel) => Focus.of(t.element(find.descendant(
        of: find.byKey(ValueKey(sleutel)), matching: find.byType(CompositedTransformTarget)).first));
    van('dsp-preamp').requestFocus();
    await t.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
    }
    if (find.byKey(const ValueKey('dsp-preamp')).evaluate().isEmpty) await zie(t, 'dsp-preamp');
    expect(preamp(), voor, reason: 'elke omlaag zette hem 0,2 dB lager, en je kwam er niet uit (17-12-2026)');
    van('dsp-preamp').requestFocus();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(preamp(), lessThan(voor));
    // Het uitgestelde bewaren.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('aanraken komt in de winkel: Bypass, bit-perfect verbergt de bewerker, een band verschuiven', (t) async {
    await t.binding.setSurfaceSize(const Size(411, 915));
    addTearDown(() => t.binding.setSurfaceSize(null));
    dsp.koppel('uit:auto', 'kef_bureau');
    await t.pumpWidget(MaterialApp(home: DspScherm(dsp: dsp, speler: speler)));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('dsp-bypass')));
    await t.pumpAndSettle();
    expect(dsp.bypass, isTrue);
    expect(dsp.codeNu, isNull);
    await t.tap(find.byKey(const ValueKey('dsp-bypass')));
    await t.pumpAndSettle();

    // Bit-perfect (exclusief) alleen op pc en Mac; de bouwstraat draait Linux.
    if (Platform.isWindows || Platform.isMacOS) {
      await t.tap(find.byKey(const ValueKey('dsp-stand-bitPerfect')));
      await t.pumpAndSettle();
      expect(dsp.standVoor('uit:auto'), VolumeStand.bitPerfect);
      expect(find.byKey(const ValueKey('dsp-profiel')), findsNothing);
    } else {
      expect(find.byKey(const ValueKey('dsp-stand-bitPerfect')), findsNothing);
    }
    await t.tap(find.byKey(const ValueKey('dsp-stand-vast')));
    await t.pumpAndSettle();
    expect(dsp.standVoor('uit:auto'), VolumeStand.vast);
    expect(find.byKey(const ValueKey('dsp-profiel')), findsOneWidget, reason: 'vast 100 % houdt de EQ');
    await t.tap(find.byKey(const ValueKey('dsp-stand-normaal')));
    await t.pumpAndSettle();

    final voor = dsp.profiel('kef_bureau')!.banden.first.db;
    await t.scrollUntilVisible(find.byKey(const ValueKey('dsp-band0-db')), 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.byKey(const ValueKey('dsp-band0-db')));
    await t.pumpAndSettle();
    await t.drag(find.byKey(const ValueKey('dsp-band0-db')), const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(dsp.profiel('kef_bureau')!.banden.first.db, isNot(voor));
    await t.scrollUntilVisible(find.byKey(const ValueKey('dsp-standaard')), -250,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('dsp-standaard')), findsOneWidget, reason: 'aangepast: terug naar standaard kan');
    await t.tap(find.byKey(const ValueKey('dsp-standaard')));
    await t.pumpAndSettle();
    expect(dsp.profiel('kef_bureau'), standaardVoor('kef_bureau'));
    // Het bewaren wacht tot het schuiven even stilstaat (400 ms): die klok laten aflopen.
    await t.pump(const Duration(seconds: 1));
  });

  test('de waarschuwing en de standen', () {
    expect(kefWaarschuwing((desk: true, deskDb: -3, wall: false, wallDb: 0), profielAan: true), contains('desk mode (−3,0 dB)'));
    expect(kefWaarschuwing((desk: true, deskDb: -3, wall: true, wallDb: -2), profielAan: false), isNull);
    expect(kefWaarschuwing((desk: false, deskDb: -3, wall: false, wallDb: -2), profielAan: true), isNull);
    expect(kefWaarschuwing(null, profielAan: true), isNull);
    const uitgang = DspApparaat(sleutel: 'uit:auto', naam: 'Systeemuitgang');
    const kef = DspApparaat(sleutel: 'spk:k', naam: 'KEF', soort: 'kef', id: 'k');
    expect(dspStandenVoor(uitgang, bureaublad: true), VolumeStand.values);
    expect(dspStandenVoor(uitgang, bureaublad: false), [VolumeStand.normaal, VolumeStand.vast]);
    expect(dspStandenVoor(kef, bureaublad: true), [VolumeStand.normaal, VolumeStand.bitPerfect]);
    expect(dspDb(-2.5), '−2,5 dB');
    expect(dspDb(0.01), '±0 dB');
    expect(dspHz(1800), '1,8 kHz');
    expect(dspHz(155), '155 Hz');
  });
}
