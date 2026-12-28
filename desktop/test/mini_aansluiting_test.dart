import 'dart:io';

import 'package:debridmusic/mini/mini_venster.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/ui/mini_speler_knop.dart';
import 'package:debridmusic/volgbron.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// De mini-speler op de pc (Saber, 28-12-2026): hoe je hem opent, en waar hij aan vastzit.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

  group('het volume dat je hoort', () {
    test('een gekozen zone: haar volume, of geen als zij er geen heeft', () {
      expect(volumeDatJeHoort(zoneGekozen: true, zone: 30, cast: true, speaker: 50, hier: 70), 30);
      expect(
        volumeDatJeHoort(zoneGekozen: true, zone: null, cast: false, speaker: null, hier: 70),
        isNull,
        reason: 'anders schuif je aan de pc terwijl de Sonos speelt',
      );
    });

    test('naar een speaker gestuurd: die speaker', () {
      expect(volumeDatJeHoort(zoneGekozen: false, zone: null, cast: true, speaker: 50, hier: 70), 50);
      expect(volumeDatJeHoort(zoneGekozen: false, zone: null, cast: true, speaker: null, hier: 70), isNull);
    });

    test('anders dit toestel; de gsm zegt daar niets, want die regelt het zelf', () {
      expect(volumeDatJeHoort(zoneGekozen: false, zone: null, cast: false, speaker: null, hier: 70), 70);
      expect(volumeDatJeHoort(zoneGekozen: false, zone: null, cast: false, speaker: null, hier: null), isNull);
    });
  });

  group('de knop in de app', () {
    const kanaal = MethodChannel('debridmusic/mini');
    tearDown(() => MiniVenster.actief = null);

    testWidgets('op elk ander toestel is hij er niet', (t) async {
      MiniVenster.actief = null;
      await t.pumpWidget(
        const MaterialApp(
          home: Material(child: Center(child: MiniSpelerKnop())),
        ),
      );
      expect(find.byType(IconButton), findsNothing);
      expect(t.getSize(find.byType(MiniSpelerKnop)), Size.zero);
    });

    testWidgets('opent en sluit het venstertje', (t) async {
      final gevraagd = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(kanaal, (c) async {
        gevraagd.add(c.method);
        return c.method == 'open' ? 1.0 : null;
      });
      MiniVenster.actief = MiniVenster(map: 'nergens', lees: () => {}, bewaar: (_) {}, toonApp: () async {});
      await t.pumpWidget(
        const MaterialApp(
          home: Material(child: Center(child: MiniSpelerKnop())),
        ),
      );
      expect(find.byTooltip('Mini-speler'), findsOneWidget);
      await t.tap(find.byType(IconButton));
      await t.pumpAndSettle();
      expect(gevraagd, ['open']);
      expect(find.byTooltip('Mini-speler sluiten'), findsOneWidget);
      await t.tap(find.byType(IconButton));
      await t.pumpAndSettle();
      expect(gevraagd, ['open', 'sluit']);
      expect(find.byTooltip('Mini-speler'), findsOneWidget);
    });
  });

  testWidgets('Windows opent het venstertje niet: dan zegt de app dat', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('debridmusic/mini'),
      (c) async => null,
    );
    MiniVenster.actief = MiniVenster(map: 'nergens', lees: () => {}, bewaar: (_) {}, toonApp: () async {});
    addTearDown(() => MiniVenster.actief = null);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: MiniSpelerKnop()))));
    await t.tap(find.byType(IconButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('De mini-speler opent hier niet'), findsOneWidget);
  });

  test('de vorm en de plek blijven onthouden na een herstart', () {
    expect(AppSettings().miniSpeler, isEmpty);
    final s = bron('lib/settings.dart');
    expect(s, contains("'mini_speler': miniSpeler,"));
    expect(s, contains("if (m['mini_speler'] case final Map mini) miniSpeler = Map<String, Object?>.from(mini);"));
  });

  test('main.dart: alleen op Windows, en de mediaknoppen blijven bij de pc zelf', () {
    final m = bron('lib/main.dart');
    expect(m, contains('final mini = Platform.isWindows\n'));
    expect(
      m,
      contains('Volgbron(lokaal: player, gekozen: gekozenZone, lokaalVoor: false)'),
      reason: 'het venstertje toont wat de balk van de app toont',
    );
    expect(m, contains('unawaited(initNowPlaying(volgbron ?? player, cover: library.coverForTrack, lokaal: player));'));
    // De pc kent de zones zelf. Deelt hij niets, dan komt er nooit een antwoord, en zou elke knop zes tellen wachten.
    expect(m, contains('if (mode.owner && eigen == null) return Future.value();'));
    expect(m, contains('if (eigen != null) return zoneLijst.zet(eigen.zones.snapshot());'));
    // De brug ruimt haar map op: daar mag niets anders in staan.
    expect(m, contains(r"map: '$logDir${Platform.pathSeparator}mini_beelden',"));
    expect('mini_beelden'.allMatches(m).length, 1);
    expect(RegExp(r'\bMiniSpelerKnop\(').allMatches(m).length, 2, reason: 'in de spelerbalk en op Nu speelt');
  });

  test('Windows: het venster zit in de app, met zijn regel in het menu bij de klok', () {
    final cmake = bron('windows/runner/CMakeLists.txt');
    for (final f in ['mini.cpp', 'mini_kanaal.cpp']) {
      expect(cmake, contains('"$f"'));
      expect(File('windows/runner/$f').existsSync(), isTrue);
    }
    expect(bron('windows/runner/icoon.cpp'), contains('L"Mini-speler"'));
    final mini = bron('windows/runner/mini.cpp');
    final sluiten = mini.substring(mini.indexOf('    case WM_CLOSE:'), mini.indexOf('    case WM_NCDESTROY:'));
    expect(
      sluiten.substring(0, sluiten.indexOf('return 0;')),
      isNot(contains('Sluit()')),
      reason: 'een installatie stuurt dit naar elk venster: dan zou hij na een update dicht blijven',
    );
    expect(sluiten, contains('SC_CLOSE'), reason: 'Alt+F4 sluit hem wel');
    final venster = bron('windows/runner/flutter_window.cpp');
    expect(venster, contains('zeg("mini")'));
    // Eerst het venstertje weg, dan pas de motor: het praat er nog mee.
    expect(venster.indexOf('mini_ = nullptr;'), lessThan(venster.indexOf('flutter_controller_ = nullptr;')));
  });
}
