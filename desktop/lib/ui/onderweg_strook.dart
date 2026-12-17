/// De strook boven de speler: "I Need You komt eraan", met een balk die volloopt en een knop Stop.
///
/// Saber koos op 17-12-2026 "Strook boven de speler" voor het wachten op een aangetikt nummer, en "verdwijnt zodra het
/// speelt". Tot dan zag je na een tik niets: de melding ging na enkele seconden weg, en het nummer liet soms minuten op
/// zich wachten.
library;

import 'package:material_ui/material_ui.dart';

import '../onderweg.dart';
import '../tv.dart';
import 'kleuren.dart';

/// Hoe hoog de strook is als er iets onderweg is.
double get strookHoogte => isTv ? 56 : 44;

/// Wat de strook over [n] zegt, achter de titel: "komt eraan op Woonkamer".
String strookZin(OnderwegNummer n) {
  final l = n.landing;
  final zone = n.zone;
  return '${onderwegTekst(l)}${zone == null || l == Landing.bibliotheek ? '' : ' op $zone'}';
}

class OnderwegStrook extends StatelessWidget {
  const OnderwegStrook(
      {super.key,
      required this.onderweg,
      required this.hoes,
      required this.kleur,
      this.rand = const EdgeInsets.only(left: 12, right: 4)});

  final Onderweg onderweg;

  /// De hoes van een nummer, zo groot als gevraagd.
  final Widget Function(OnderwegNummer n, double maat) hoes;

  /// Dezelfde kleur als de spelerbalk eronder.
  final Color kleur;
  final EdgeInsets rand;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: onderweg,
        builder: (context, _) {
          final wacht = onderweg.wachtend;
          return wacht.isEmpty ? const SizedBox(width: double.infinity) : _strook(wacht.first, wacht.length - 1);
        },
      );

  Widget _strook(OnderwegNummer n, int meer) {
    void stop() => onderweg.stop(n);
    final stijl = TextStyle(fontSize: isTv ? 16 : 13, color: kTekst, fontWeight: FontWeight.w600);
    return Container(
      key: const ValueKey('onderweg-strook'),
      height: strookHoogte,
      color: kleur,
      child: Column(children: [
        // Op een tv geen lopende balk zolang het nog zoekt: die tekent 60 beelden per seconde.
        SizedBox(
          height: 2,
          child: LinearProgressIndicator(
              value: n.deel ?? (isTv ? 0 : null),
              backgroundColor: kLijn,
              valueColor: AlwaysStoppedAnimation(kAccent2)),
        ),
        Expanded(
          child: Padding(
            padding: rand,
            child: Row(children: [
              hoes(n, isTv ? 40 : 30),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: n.titel),
                      TextSpan(
                          text: ' ${strookZin(n)}', style: TextStyle(color: kGedempt, fontWeight: FontWeight.w500)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: stijl,
                  ),
                ),
              ),
              if (meer > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text('+$meer', style: TextStyle(fontSize: isTv ? 15 : 12, color: kGedempt)),
                ),
              const SizedBox(width: 4),
              if (isTv)
                Pressable(
                  onPressed: stop,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Text('Stop', style: stijl),
                  ),
                )
              else
                TextButton(
                  onPressed: stop,
                  style: TextButton.styleFrom(
                      minimumSize: const Size(56, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  child: const Text('Stop'),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
