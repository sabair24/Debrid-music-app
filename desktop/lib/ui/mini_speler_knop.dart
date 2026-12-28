/// De knop die het venstertje van de mini-speler opent en sluit (Saber, 28-12-2026: "Icoontje bij de klok, Knop in de
/// app"). In de spelerbalk en op Nu speelt; alleen op Windows, want elders bestaat het venstertje niet.
library;

import 'package:material_ui/material_ui.dart';

import '../mini/mini_venster.dart';
import 'kleuren.dart';

class MiniSpelerKnop extends StatelessWidget {
  const MiniSpelerKnop({super.key, this.maat = 20});
  final double maat;

  @override
  Widget build(BuildContext context) {
    final mini = MiniVenster.actief;
    if (mini == null) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: mini.open,
      builder: (context, open, _) => IconButton(
        key: const ValueKey('mini-speler-knop'),
        tooltip: open ? 'Mini-speler sluiten' : 'Mini-speler',
        iconSize: maat,
        color: open ? kAccent : kGedempt,
        icon: const Icon(Icons.picture_in_picture_alt_rounded),
        onPressed: () async {
          if (open) return mini.sluit();
          final melder = ScaffoldMessenger.maybeOf(context);
          if (!await mini.toon()) {
            melder?.showSnackBar(const SnackBar(content: Text('De mini-speler opent hier niet')));
          }
        },
      ),
    );
  }
}
