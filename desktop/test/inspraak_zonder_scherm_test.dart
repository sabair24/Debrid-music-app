/// De microfoon op een toestel waar de app eerst zonder scherm draait.
///
/// **Waarom.** Saber, 17-12-2026, met een foto van de Shield: *"Nee ik zie niets, geen microfoon op shield."* Na de
/// update was de app vanzelf herstart, zonder scherm (OntvangerDienst). De vraag "kan je hier inspreken?" kwam toen er
/// nog geen MainActivity was om te antwoorden, het antwoord was nee, en ze werd nooit meer gesteld.
library;

import 'dart:async';

import 'package:debridmusic/inspraak.dart';
import 'package:debridmusic/ui/inspraak_knop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Antwoordt nee zolang er geen scherm is, zoals een kanaal dat niemand aansloot.
class _Poort extends InspraakPoort {
  bool scherm = false;
  int keer = 0;
  Completer<bool>? traag;

  @override
  Future<bool> kan() async {
    keer++;
    return traag?.future ?? Future.value(scherm);
  }
}

void main() {
  setUp(vergeetInspraak);
  tearDown(vergeetInspraak);

  Future<void> inBeeld(WidgetTester t) async {
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  Future<void> uitBeeld(WidgetTester t) async {
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  testWidgets('DE KERN: zonder scherm begonnen, en de microfoon staat er zodra de app in beeld komt', (t) async {
    final p = _Poort();
    await uitBeeld(t);
    await zoekInspraakUit(p, true);
    expect(inspraakKan.value, isFalse);
    await t.pumpWidget(MaterialApp(home: AlsInspraakKan(bouw: (_) => const Icon(Icons.mic_none_rounded))));
    expect(find.byIcon(Icons.mic_none_rounded), findsNothing);

    p.scherm = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await inBeeld(t);
    await t.pump();
    expect(inspraakKan.value, isTrue);
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
  });

  testWidgets('komt het scherm er terwijl het eerste antwoord nog onderweg is, dan telt dat mee', (t) async {
    final p = _Poort()..traag = Completer<bool>();
    await uitBeeld(t);
    final eerste = zoekInspraakUit(p, true);
    final oud = p.traag!;
    p
      ..traag = null
      ..scherm = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await inBeeld(t);
    expect(inspraakKan.value, isTrue);
    oud.complete(false);
    await eerste;
    expect(inspraakKan.value, isTrue, reason: 'het late nee van voor het scherm haalt de microfoon niet weg');
  });

  testWidgets('DE GRENS: na een ja vraagt hij het niet meer', (t) async {
    final p = _Poort()..scherm = true;
    await zoekInspraakUit(p, true);
    expect(p.keer, 1);
    await uitBeeld(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await inBeeld(t);
    expect(p.keer, 1);
  });
}
