// "DebridMusic helemaal afsluiten" in Instellingen, naast "Opstarten met Windows" (Saber, 20-12-2026: "iets waar ik wel
// echt alles kan sluiten"). Alleen waar het kruisje de app laat draaien. Zie icoon_bij_de_klok.dart.
library;

import 'package:material_ui/material_ui.dart';

import '../tv.dart' show rijRand;
import 'kleuren.dart';

class AfsluitRegel extends StatelessWidget {
  const AfsluitRegel({super.key, required this.sluitAf});
  final VoidCallback sluitAf;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: rijRand,
        dense: true,
        title: const Text('Helemaal afsluiten', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        subtitle: Text(
            'Met het kruisje blijft DebridMusic aan, met een icoontje bij de klok. Hiermee stopt alles: je gsm, tv en '
            'speakers vinden je muziek dan niet meer.',
            style: TextStyle(color: kGedempt, fontSize: 11.5)),
        trailing: OutlinedButton(
          key: const ValueKey('instelling-helemaal-afsluiten'),
          onPressed: sluitAf,
          child: const Text('Afsluiten'),
        ),
      );
}
