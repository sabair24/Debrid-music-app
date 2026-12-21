// De schakelaar "Opstarten met Windows" in Instellingen, alleen op een Windows-pc. Zie opstarten_met_windows.dart.
library;

import 'package:material_ui/material_ui.dart';

import '../icoon_bij_de_klok.dart';
import '../opstarten_met_windows.dart';
import '../tv.dart' show rijRand;
import 'kleuren.dart';

class OpstartKeuze extends StatefulWidget {
  const OpstartKeuze({super.key, this.opstart, this.bijDeKlok});

  /// Alleen voor de toets.
  final OpstartenMetWindows? opstart;

  /// Start hij met Windows als icoontje bij de klok? Leeg: waar het kruisje de app laat draaien (de pc die de bron is).
  final bool? bijDeKlok;

  @override
  State<OpstartKeuze> createState() => _OpstartKeuzeState();
}

class _OpstartKeuzeState extends State<OpstartKeuze> {
  late final _opstart = widget.opstart ?? OpstartenMetWindows();
  OpstartStand? _stand;
  bool _mislukt = false;

  @override
  void initState() {
    super.initState();
    _opstart.lees().then((s) {
      if (mounted) setState(() => _stand = s);
    });
  }

  Future<void> _zet(bool aan) async {
    final s = await _opstart.zet(aan);
    if (!mounted) return;
    setState(() {
      _stand = s;
      _mislukt = aan ? s == OpstartStand.uit : s != OpstartStand.uit;
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
        key: const ValueKey('instelling-opstarten-met-windows'),
        contentPadding: rijRand,
        dense: true,
        value: _stand == OpstartStand.aan,
        // Tot Windows geantwoord heeft, staat hij nog niet klaar.
        onChanged: _stand == null ? null : _zet,
        title: const Text('Opstarten met Windows', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        subtitle: Text(
            _mislukt
                ? 'Dat lukte niet: Windows nam de wijziging niet aan.'
                : _stand == OpstartStand.tegengehouden
                    ? 'In Windows zelf staat DebridMusic uit. Zet het daar aan: Instellingen → Apps → Opstarten.'
                    : (widget.bijDeKlok ?? IcoonBijDeKlok.actief != null)
                        ? 'Zodra je je aanmeldt, staat DebridMusic klaar als icoontje bij de klok (soms achter het '
                            'pijltje ^). Zo vinden je gsm, tv en speakers je muziek meteen.'
                        : 'Zodra je je aanmeldt, staat DebridMusic klein in de taakbalk klaar. Zo vinden je gsm, tv '
                            'en speakers je muziek meteen.',
            style: TextStyle(color: kGedempt, fontSize: 11.5)),
      );
}
