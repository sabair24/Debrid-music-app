// Op een tv draait de app ook als dienst zonder scherm: dan wordt de interface niet gebouwd (Saber, 18-12-2026). Apart van
// tv_sluimer_test.dart, want een widgettoets zet het net voor het hele bestand uit.
import 'package:debridmusic/ui/pas_met_scherm.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('de interface bouwt pas als er een scherm is, en blijft dan staan', (t) async {
    final b = t.binding;
    b.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    var begonnen = 0;
    await t.pumpWidget(PasMetScherm(child: _Telt(() => begonnen++)));
    expect(begonnen, 0);
    b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(begonnen, 1);
    b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(begonnen, 1, reason: 'terug naar de app begint niet opnieuw');
  });
}

class _Telt extends StatefulWidget {
  const _Telt(this.begin);
  final VoidCallback begin;
  @override
  State<_Telt> createState() => _TeltState();
}

class _TeltState extends State<_Telt> {
  @override
  void initState() {
    super.initState();
    widget.begin();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
