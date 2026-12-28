import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// De widgets op de echte gsm (S26, 28-12-2026). Een widget draait in het startscherm en niet in Flutter, dus dit leest de
/// layouts en de bron. Alle vier waren ze op de emulator niet te zien.
void main() {
  const v31 = 'android/app/src/main/res/layout-v31';
  final tekenaar = File('android/app/src/main/kotlin/com/debridmusic/app/widget/WidgetTekenaar.kt').readAsStringSync();

  test('de cd wordt niet recht afgesneden als het vak hoger is dan het voorbeeld', () {
    final vlakken = [
      for (final f in Directory(v31).listSync().whereType<File>())
        if (RegExp(r'w_([a-e]|leeg)_\d\d\.xml$').hasMatch(f.path)) f,
    ];
    expect(vlakken.length, greaterThanOrEqualTo(15));
    for (final f in vlakken) {
      final wortel = RegExp(r'<FrameLayout [^>]*>').firstMatch(f.readAsStringSync())!.group(0)!;
      // Het vlak zelf knipt met zijn ronde hoeken (clipToOutline); zonder dit knipt het ook elk kind op zijn eigen vak.
      expect(wortel, contains('android:clipChildren="false"'), reason: f.path);
    }
  });

  test('een kleine wijziging laat de draaiende cd met rust', () {
    // Samsung stuurt ook bij een kleine wijziging het hele beeld door. Zonder vast nummer wordt de cd dan vervangen, en
    // springt hij terug naar zijn beginstand.
    expect(RegExp(r'\baddView\(').allMatches(tekenaar), isEmpty);
    expect(RegExp(r'\baddStableView\(').allMatches(tekenaar).length, greaterThanOrEqualTo(6));
    expect(tekenaar, contains('removeAllViews(R.id.w_in)'), reason: 'anders komt er bij elke wijziging een cd bij');
  });

  test('het kleine schermpje heeft een eigen regel voor de speaker', () {
    final klein = File('$v31/w_e_42.xml').readAsStringSync();
    for (final id in ['w_lcd1', 'w_lcd2', 'w_lcd3', 'w_tijd']) {
      expect(klein, contains('@+id/$id"'));
    }
  });

  test('een lampje dat uit is, lijkt ook uit', () {
    final kleur = RegExp(r'<solid android:color="#FF([0-9A-F]{6})"/>');
    int licht(String naam) {
      final k = kleur.firstMatch(File('android/app/src/main/res/drawable/$naam.xml').readAsStringSync())!.group(1)!;
      return [0, 2, 4].map((i) => int.parse(k.substring(i, i + 2), radix: 16)).reduce((a, b) => a + b) ~/ 3;
    }

    expect(licht('w_led_uit'), greaterThan(170), reason: 'een donkere stip op lichte kunststof leek aan');
  });

  test('de wekkers van de widget wekken het toestel nooit', () {
    final bron = File('android/app/src/main/kotlin/com/debridmusic/app/widget/WidgetTekenaar.kt').readAsStringSync();
    final zet = RegExp(r'\ba\.set\w*\(([\w.]+)').allMatches(bron).map((m) => m[1]).toList();
    expect(zet, isNotEmpty);
    expect(zet.toSet(), {'AlarmManager.RTC'}, reason: 'met het scherm uit ziet niemand de widget');
  });

  test('uit zichzelf vraagt de widget alleen iets op bewezen wifi, nooit op mobiele data', () {
    final bron = File('android/app/src/main/kotlin/com/debridmusic/app/widget/Widgets.kt').readAsStringSync();
    final van = bron.indexOf('private fun moetVragen');
    final stuk = bron.substring(van, bron.indexOf('private fun vraagEnTeken'));
    expect(stuk, contains('opWifi(c)'));
    // Van een app die net nog sliep, houdt Android het actieve netwerk achter: "onbekend" was op de emulator mobiel.
    expect(stuk, isNot(contains('netsoort(')));
    expect(stuk, isNot(contains('.activeNetwork')));
  });
}
