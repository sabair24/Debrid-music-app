/// De microfoon op het scherm (Saber, 16-12-2026): groot in "Zeg wat je wil horen", klein op het startscherm, in Nu
/// speelt en in de zoekvelden. Waar je niet kan inspreken ([inspraakKan]), staat er niets.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../inspraak.dart';
import '../tv.dart' show TvLabelled, isTv;
import 'kleuren.dart';
import 'maten.dart';

/// Toont [bouw] alleen op een toestel waar je kan inspreken.
class AlsInspraakKan extends StatelessWidget {
  const AlsInspraakKan({super.key, required this.bouw, this.anders = const SizedBox.shrink()});
  final WidgetBuilder bouw;
  final Widget anders;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: inspraakKan, builder: (context, kan, _) => kan ? bouw(context) : anders);
}

WidgetStateProperty<Color> _vol(Color gekozen, Color anders) =>
    WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? gekozen : anders);

Color _opAccent() => kAccent2.computeLuminance() > .4 ? Colors.black : Colors.white;

/// De microfoon zelf, met een kring die meebeweegt met je stem.
class MicBol extends StatelessWidget {
  const MicBol({super.key, required this.oor, required this.op, this.maat = 56, this.tip = 'Inspreken', this.focus});
  final Inspraak oor;
  final FocusNode? focus;
  final VoidCallback? op;
  final double maat;
  final String tip;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: oor,
        builder: (context, _) {
          final aan = oor.bezig;
          final rondtAf = oor.fase == InspraakFase.rondtAf;
          return SizedBox.square(
            // De kring groeit tot anderhalf keer de knop: die ruimte staat er altijd, zodat er niets verspringt.
            dimension: maat * 1.5,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (aan)
                  ValueListenableBuilder<double>(
                    valueListenable: oor.niveau,
                    builder: (_, n, _) => AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      width: maat * (1.08 + .4 * n),
                      height: maat * (1.08 + .4 * n),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: kAccent2.withValues(alpha: .22)),
                    ),
                  ),
                SizedBox.square(
                  dimension: maat,
                  child: IconButton.filled(
                    focusNode: focus,
                    tooltip: aan ? 'Klaar met praten' : tip,
                    style: IconButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: aan ? kAccent2 : kVerzonken,
                        foregroundColor: aan ? _opAccent() : kAccent2,
                        side: aan ? null : BorderSide(color: kAccent2.withValues(alpha: .45)))
                        // Vanaf de bank moet je zien dat de selectie hier staat.
                        .copyWith(
                            backgroundColor: isTv && !aan ? _vol(kAccent2, kVerzonken) : null,
                            foregroundColor: isTv && !aan ? _vol(_opAccent(), kAccent2) : null),
                    onPressed: op,
                    icon: rondtAf
                        ? SizedBox.square(
                            dimension: maat * .36,
                            child: CircularProgressIndicator(strokeWidth: 2, color: _opAccent()))
                        : Icon(aan ? Icons.graphic_eq_rounded : Icons.mic_rounded, size: maat * .48),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

/// De rij onder de zin in "Zeg wat je wil horen": de microfoon, wat hij doet, en NL of EN.
class InspraakRij extends StatelessWidget {
  const InspraakRij(
      {super.key, required this.oor, required this.taal, required this.kiesTaal, required this.op, this.focus});
  final Inspraak oor;

  /// Van de microfoon: op een tv staat de selectie daar zodra je mag praten.
  final FocusNode? focus;
  final InspraakTaal taal;
  final ValueChanged<InspraakTaal> kiesTaal;

  /// Null: even niet (er loopt al een opdracht).
  final VoidCallback? op;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: oor,
        builder: (context, _) {
          final (kop, uitleg) = switch (oor.fase) {
            InspraakFase.stil => (isTv ? 'Druk op OK en praat' : 'Tik en praat', 'Zwijg je even, dan gaat hij vanzelf verder.'),
            InspraakFase.begint => ('Even wachten…', ''),
            InspraakFase.luistert =>
              ('Ik luister', isTv ? 'Praat in je afstandsbediening.' : 'Zeg gewoon wat je wil.'),
            InspraakFase.rondtAf => ('Even verwerken…', ''),
          };
          return Row(
            children: [
              // De zin ernaast zegt het al; een onderschrift viel op een tv over de melding eronder.
              TvLabelled(label: '', child: MicBol(oor: oor, op: op, focus: focus)),
              const SizedBox(width: kRuimte8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kop, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                    if (uitleg.isNotEmpty)
                      Text(uitleg, style: TextStyle(fontSize: 12, color: kGedempt, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: kRuimte8),
              // Eén knopje in plaats van twee naast elkaar: op een smalle gsm bleef er anders geen plaats voor de
              // tekst.
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: kAccent2,
                    side: BorderSide(color: kAccent2.withValues(alpha: .45))),
                // Terwijl je praat luistert het toestel al in één taal.
                onPressed: oor.bezig
                    ? null
                    : () => kiesTaal(InspraakTaal.values[(taal.index + 1) % InspraakTaal.values.length]),
                child: Tooltip(
                  message: taal == InspraakTaal.nl ? 'Je praat Nederlands; tik voor Engels' : 'Je praat Engels; tik voor Nederlands',
                  child: Text(taal.kort, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          );
        },
      );
}

/// De microfoon in een zoekveld: wat je zegt, komt in het veld te staan.
class MicInZoekveld extends StatefulWidget {
  const MicInZoekveld(
      {super.key,
      required this.maak,
      required this.taal,
      required this.woorden,
      required this.ctl,
      required this.klaar,
      required this.zeg,
      this.maat = 19});
  final Inspraak Function() maak;
  final InspraakTaal Function() taal;
  final List<String> Function() woorden;
  final TextEditingController ctl;

  /// Zoek hierop.
  final ValueChanged<String> klaar;

  /// Toon waarom het niet lukte.
  final ValueChanged<String> zeg;
  final double maat;

  @override
  State<MicInZoekveld> createState() => _MicInZoekveldState();
}

class _MicInZoekveldState extends State<MicInZoekveld> {
  Inspraak? _oor;

  @override
  void dispose() {
    _oor?.dispose();
    super.dispose();
  }

  void _zet(String t) =>
      widget.ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));

  Future<void> _tik() async {
    final oor = _oor ??= widget.maak()
      ..addListener(() {
        if (!mounted) return;
        if (_oor!.bezig && _oor!.tekst.isNotEmpty) _zet(_oor!.tekst);
        setState(() {});
      });
    if (oor.bezig) return oor.klaar();
    FocusManager.instance.primaryFocus?.unfocus();
    final v = await oor.luister(widget.taal(), woorden: widget.woorden());
    if (!mounted) return;
    if (v == null) {
      if (oor.fout case final f?) widget.zeg(f);
      return;
    }
    // Een zin krijgt van Apple een punt; in een zoekveld hoort die er niet.
    final t = v.tekst.replaceFirst(RegExp(r'[.?!]+$'), '').trim();
    _zet(t);
    if (t.isNotEmpty) widget.klaar(t);
  }

  @override
  Widget build(BuildContext context) => AlsInspraakKan(
        bouw: (context) {
          final aan = _oor?.bezig ?? false;
          return IconButton(
            tooltip: aan ? 'Klaar met praten' : 'Inspreken',
            visualDensity: VisualDensity.compact,
            onPressed: () => unawaited(_tik()),
            icon: Icon(aan ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                size: widget.maat, color: aan ? kAccent2 : kGedempt),
          );
        },
      );
}
