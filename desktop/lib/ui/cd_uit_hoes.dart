/// De cd die op de albumpagina uit de hoes komt: met de muis als je hem aanwijst, op een aanraakscherm met een tik.
///
/// Saber, 02-01-2027: *"ook in de album detail pagina als ik over de cd hover, mag de cd er uit komen, en bij gsm en ipad 1 maal op
/// tikken, uit, weer tikken weer in de hoes"*. Twee snelle tikken draaien de hoes om, zoals altijd ([DubbelTikVlak]).
library;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import 'draaihoes.dart';

class CdUitHoes extends StatefulWidget {
  const CdUitHoes(
      {super.key,
      required this.maat,
      required this.reis,
      required this.plek,
      required this.speelt,
      required this.draai,
      required this.onDubbel,
      required this.bouw});

  /// De zijde van de hoes, en hoeveel breder het vak is waar de cd in uitschuift.
  final double maat, reis;

  /// Waar de hoes en de cd in dat vak staan: 0 is erin, 1 is eruit.
  final ({double hoes, double schijf}) Function(double t) plek;

  /// Klinkt dit album nu? Dan is de cd er vanzelf uit, en draait hij.
  final bool speelt;
  final DraaiHoesController draai;
  final VoidCallback onDubbel;
  final Widget Function(bool uit) bouw;

  @override
  State<CdUitHoes> createState() => _CdUitHoesState();
}

class _CdUitHoesState extends State<CdUitHoes> {
  final _tikken = TweeTikken();
  bool _muis = false;

  /// Wat een vinger koos. Null: vanzelf.
  bool? _hand;

  /// Was de vorige tik de eerste van twee, dan hoort hij bij het omdraaien en telt hij niet.
  VoidCallback? _neemTerug;

  bool get _uit => _muis || (_hand ?? widget.speelt);

  @override
  void didUpdateWidget(CdUitHoes oud) {
    super.didUpdateWidget(oud);
    if (oud.speelt != widget.speelt) _hand = null;
  }

  @override
  void dispose() {
    _tikken.dispose();
    super.dispose();
  }

  /// Ligt [p] op de hoes of op wat er van de cd te zien is? Ernaast is het vak leeg.
  bool _raakt(Offset p) {
    final x = widget.plek(_uit ? 1 : 0), m = widget.maat;
    return Rect.fromLTWH(x.hoes, 0, m, m).contains(p) || Rect.fromLTWH(x.schijf, m * .04, m * .92, m * .92).contains(p);
  }

  // Meteen, zonder op een tweede tik te wachten: dat voelt anders traag.
  void _tik(Offset p) {
    if (_tikken.hoortBijDubbel || !widget.draai.voorInRust.value || !_raakt(p)) return;
    final was = _hand, nu = !_uit;
    _neemTerug = () => _hand = was;
    setState(() => _hand = nu);
  }

  void _dubbel() {
    if (_neemTerug case final terug?) setState(terug);
    _neemTerug = null;
    widget.onDubbel();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        // Pas als de muis echt beweegt: gaat de pagina open onder een muis die stilstaat, dan blijft de cd erin.
        onHover: (e) {
          if (!_muis && e.kind == PointerDeviceKind.mouse && _raakt(e.localPosition)) setState(() => _muis = true);
        },
        onExit: (_) {
          if (_muis) setState(() => _muis = false);
        },
        child: Listener(
          onPointerDown: (e) {
            if (e.kind == PointerDeviceKind.mouse) _neemTerug = null;
          },
          child: DubbelTikVlak(
            tikken: _tikken,
            onDubbel: _dubbel,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus},
              onTapUp: (d) => _tik(d.localPosition),
              child: widget.bouw(_uit),
            ),
          ),
        ),
      );
}
