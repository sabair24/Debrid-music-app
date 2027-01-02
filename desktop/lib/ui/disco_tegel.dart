/// Een plaat in de discografie van een artiest: de hoes, de titel en het jaar.
library;

import 'package:material_ui/material_ui.dart';

import '../tv.dart' show Pressable;
import 'cd_schuif.dart';
import 'kleuren.dart';
import 'tegel.dart' show HoesBouwer;

/// Op een aanraakscherm haalt één tik de cd uit de hoes en opent de tweede de plaat ([CdSchuif]); met een muis komt hij eruit bij het
/// aanwijzen, en opent een klik meteen.
class DiscoTegel extends StatefulWidget {
  const DiscoTegel(
      {super.key, required this.hoes, required this.titel, required this.onder, required this.onTap, this.schijf, this.voorladen});

  final HoesBouwer hoes;
  final String titel, onder;
  final VoidCallback onTap;

  /// De cd achter de hoes. Null: geen, en dan opent ook een vinger meteen.
  final HoesBouwer? schijf;

  /// Leest wat de cd nodig heeft, voor hij uitschuift.
  final Future<Object?> Function()? voorladen;

  @override
  State<DiscoTegel> createState() => _DiscoTegelState();
}

class _DiscoTegelState extends State<DiscoTegel> with CdSchuif {
  @override
  bool get heeftCd => widget.schijf != null;

  @override
  Future<void>? cdKlaarleggen() => _geladen ??= widget.voorladen?.call().then<void>((_) {});
  Future<void>? _geladen;

  // Een [Pressable] en geen kale InkWell: die tekent op een tv het antwoord op "waar sta ik". Zonder dit gaf dit raster geen enkel
  // teken -- twee afdrukken vóór en ná een pijltoets verschilden 0,00 (Shield, 12-09-2026), terwijl de rij "Klinkt als" ernaast wel
  // meegroeide. Groeien en geen ring: een lijn om een hoes is een kader om precies datgene waar je naar kijkt -- zie
  // [Pressable.ringOnFocus].
  @override
  Widget build(BuildContext context) => MouseRegion(
        // Zoals elke andere albumtegel (Saber, 02-01-2027: "ja doe maar").
        onEnter: (_) => muisErop(),
        onExit: (_) => muisEraf(),
        child: voelt(_tegel()),
      );

  Widget _tegel() => Pressable(
        onPressed: () => isTik ? tik(widget.onTap) : widget.onTap(),
        borderRadius: BorderRadius.circular(12),
        ringOnFocus: false,
        schaduwOpFocus: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) => CdAchterHoes(
                maat: c.maxWidth,
                uit: cdUit,
                terug: cdTerug,
                schijf: cdGebouwd ? widget.schijf : null,
                child: widget.hoes(c.maxWidth),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(widget.titel,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          Text(widget.onder, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kGedempt, fontSize: 11)),
        ]),
      );
}
