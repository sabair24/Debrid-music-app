// De naam van een artiest in letters, zoals de kop van zijn pagina hem zet: voor de kop zelf en voor "Kop aanpassen".
import 'package:material_ui/material_ui.dart';

import 'typografie.dart';

/// De letters van de naam op [maat].
TextStyle kopNaamStijl(double maat) => kDisplay.copyWith(fontSize: maat, letterSpacing: -maat * .027);

/// De regels van een artiestnaam in de kop, in hoofdletters.
///
/// Eén regel zolang hij in [breedte] past; anders gaat er per regel zoveel woorden mee als er passen,
/// elke volgende regel [inspring] smaller. Nooit midden in een woord: een woord dat alleen al te breed
/// is, krijgt een eigen regel (de kop laat het dan krimpen).
List<String> naamRegels(String naam, TextStyle stijl, double breedte,
    {double inspring = 0, TextScaler schaal = TextScaler.noScaling}) {
  final woorden = naam.trim().toUpperCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (woorden.isEmpty) return const [''];
  if (!breedte.isFinite || breedte <= 0) return [woorden.join(' ')];
  double breed(String tekst) {
    final tp = TextPainter(
        text: TextSpan(text: tekst, style: stijl), textDirection: TextDirection.ltr, textScaler: schaal, maxLines: 1)
      ..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }

  final regels = <String>[];
  var huidig = '';
  for (final w in woorden) {
    final proef = huidig.isEmpty ? w : '$huidig $w';
    final ruimte = regels.isEmpty ? breedte : breedte - inspring;
    if (huidig.isEmpty || breed(proef) <= ruimte) {
      huidig = proef;
    } else {
      regels.add(huidig);
      huidig = w;
    }
  }
  regels.add(huidig);
  return regels;
}

/// De naam, over zoveel regels als nodig ([naamRegels]).
class KopNaam extends StatelessWidget {
  const KopNaam({super.key, required this.naam, required this.grootte, this.kleur});

  final String naam;
  final double grootte;
  final Color? kleur;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        // Gemeten in het lettertype waarin getekend wordt. Zonder de stijl van de pagina mat dit met het lettertype van het
        // toestel, en brak een naam af die er nog naast paste.
        final stijl = DefaultTextStyle.of(context).style.merge(kopNaamStijl(grootte)).copyWith(color: kleur);
        final regels = naamRegels(naam, stijl, c.maxWidth,
            inspring: grootte * .52, schaal: MediaQuery.textScalerOf(context));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < regels.length; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : grootte * .52),
                // Krimpen in plaats van afkappen: een woord dat alleen al te breed is
                // ("AND THE WAILE…" op een gsm van 46 punten). Een naam die je niet
                // helemaal kunt lezen is geen kop.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(regels[i], maxLines: 1, style: stijl),
                ),
              ),
          ],
        );
      });
}
