/// Wat een pictogram doet, in woorden, zodra de afstandsbediening erop staat.
///
/// Een pictogram draagt zijn betekenis in een tip, en die komt met een muis of met een lange druk. Een
/// afstandsbediening doet geen van beide: zonder woorden zijn vier kleine tekens naast elkaar van drie meter ver niets.
///
/// **Waarom een laag over alles, en geen tekst onder de knop (Saber, 17-12-2026).** *"Kijk eens bij ontdek, die iconen
/// trekken op niets, plus tekst dat wordt afgesneden … de iconen niet mooi op een rij, tekst valt buiten kader."* Het
/// woord stond in een vak onder zijn eigen knop. Dat vak hield altijd plaats vrij, dus stond elk icoon mét een woord
/// hoger dan het icoon ernaast zonder; en een rij die knipt, knipte ook het woord. Voor Nu speelt en de spelerbalk was
/// dat al twee keer rij per rij rechtgezet (14-12 en 16-12-2026), en elke andere rij had het nog.
///
/// Nu neemt het woord nergens plaats in: het ligt één keer over het hele scherm, onder of boven de knop die de
/// markering heeft, en blijft binnen de rand die een tv kan wegsnijden. Een knop met een tip ([IconButton.tooltip])
/// krijgt zijn woord vanzelf; [TvLabelled] geeft een korter woord, of een woord aan iets dat geen [IconButton] is.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tv.dart';
import 'kleuren.dart';

/// Zoveel beelden na elkaar op dezelfde plek, en het woord mag komen. Een pijl laat de lijst eerst naar zijn vaste plek
/// schuiven ([tvVastePlek], 220 ms): een woord dat meeschuift leest niemand.
const int kOnderschriftStil = 2;

/// Het woord bij wat nu de markering heeft, of null als het geen woord nodig heeft.
String? onderschriftVan(FocusNode? knoop) {
  final ctx = knoop?.context;
  if (ctx == null || knoop is FocusScopeNode) return null;
  final woord = ctx.findAncestorWidgetOfExactType<TvLabelled>()?.label ??
      ctx.findAncestorWidgetOfExactType<IconButton>()?.tooltip;
  return woord == null ? null : kortWoord(woord);
}

/// Een tip legt uit, een onderschrift benoemt: "Voorproef van 30 s (niets wordt gedownload)" wordt "Voorproef van 30 s".
/// Null als er niets overblijft.
String? kortWoord(String tip) {
  final i = tip.indexOf(' (');
  final kort = (i > 0 ? tip.substring(0, i) : tip).trim();
  return kort.isEmpty ? null : kort;
}

/// Waar het woord komt: onder de knop, of erboven als het daar niet past. [knop] en [scherm] in punten, [maat] is die
/// van het vlakje, [rand] wat een tv mag wegsnijden. Zuiver, voor de toets.
///
/// Ook erboven als de knop in het onderste kwart staat: daar zit de spelerbalk, en een woord eronder ligt over de
/// tijdbalk.
Offset onderschriftPlek({required Rect knop, required Size maat, required Size scherm, required EdgeInsets rand}) {
  const lucht = 4.0;
  final rechts = math.max(rand.left, scherm.width - rand.right - maat.width);
  final x = (knop.center.dx - maat.width / 2).clamp(rand.left, rechts).toDouble();
  final eronder = knop.bottom + lucht;
  final erboven = knop.top - lucht - maat.height;
  final past = eronder + maat.height <= scherm.height - rand.bottom;
  final laag = knop.center.dy > scherm.height * .75;
  return Offset(x, (past && !laag) || erboven < 0 ? eronder : erboven);
}

/// De laag zelf, één keer om de hele app (main.dart, in de `builder` van de MaterialApp). Buiten een tv het kind.
class TvOnderschriftLaag extends StatefulWidget {
  const TvOnderschriftLaag({super.key, required this.child});

  final Widget child;

  @override
  State<TvOnderschriftLaag> createState() => _TvOnderschriftLaagState();
}

class _TvOnderschriftLaagState extends State<TvOnderschriftLaag> {
  final _hier = GlobalKey();
  FocusNode? _knoop;
  String? _woord;
  Rect? _plek;
  int _stil = 0;
  bool _toon = false;

  /// Loopt er al een oogje op het volgende beeld?
  bool _wacht = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_kijk);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_kijk);
    super.dispose();
  }

  void _kijk() {
    if (!mounted || !isTv) return;
    final knoop = FocusManager.instance.primaryFocus;
    final woord = onderschriftVan(knoop);
    if (identical(knoop, _knoop) && woord == _woord) return;
    _knoop = knoop;
    _woord = woord;
    _verberg();
    if (woord != null) _opVolgendBeeld();
  }

  void _verberg() {
    _stil = 0;
    _plek = null;
    if (_toon) setState(() => _toon = false);
  }

  void _opVolgendBeeld() {
    if (_wacht) return;
    _wacht = true;
    final b = WidgetsBinding.instance;
    // Staat het woord er al, dan kijkt dit alleen mee met beelden die toch komen; het vraagt er zelf geen.
    if (!_toon) b.ensureVisualUpdate();
    b.addPostFrameCallback((_) {
      _wacht = false;
      if (mounted && _woord != null) _volg();
    });
  }

  /// Staat de knop stil, dan komt het woord; beweegt hij, dan gaat het weg tot hij weer stilstaat.
  void _volg() {
    final r = _rechthoek();
    final zelfde = r != null && _plek != null && (r.topLeft - _plek!.topLeft).distance < .5 && r.size == _plek!.size;
    if (zelfde) {
      // Dezelfde knop kan van woord wisselen (Afspelen, en dan Download stoppen).
      final nu = onderschriftVan(_knoop);
      if (nu != _woord) {
        _woord = nu;
        _verberg();
      } else if (!_toon && ++_stil >= kOnderschriftStil) {
        setState(() => _toon = true);
      }
    } else {
      _verberg();
      _plek = r;
      if (r == null && _knoop?.context == null) return;
    }
    if (_woord != null) _opVolgendBeeld();
  }

  Rect? _rechthoek() {
    final doel = _knoop?.context?.findRenderObject();
    final laag = _hier.currentContext?.findRenderObject();
    if (doel is! RenderBox || !doel.attached || !doel.hasSize || laag is! RenderBox || !laag.hasSize) return null;
    return MatrixUtils.transformRect(doel.getTransformTo(laag), Offset.zero & doel.size);
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    final plek = _plek;
    return Stack(key: _hier, fit: StackFit.expand, children: [
      widget.child,
      if (_toon && plek != null && _woord != null)
        IgnorePointer(
          child: ExcludeSemantics(
            child: CustomSingleChildLayout(
              delegate: _Plek(plek, tvOverscan),
              child: _Vlakje(_woord!),
            ),
          ),
        ),
    ]);
  }
}

class _Plek extends SingleChildLayoutDelegate {
  const _Plek(this.knop, this.rand);
  final Rect knop;
  final EdgeInsets rand;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints(maxWidth: math.min(380, c.maxWidth - rand.horizontal), maxHeight: c.maxHeight);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      onderschriftPlek(knop: knop, maat: childSize, scherm: size, rand: rand);

  @override
  bool shouldRelayout(_Plek oud) => oud.knop != knop || oud.rand != rand;
}

class _Vlakje extends StatelessWidget {
  const _Vlakje(this.woord);
  final String woord;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        key: const ValueKey('tv-onderschrift'),
        decoration: BoxDecoration(
          color: kPaneelHoog,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 4))],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          // Boven de Navigator is er geen Material, en dan krijgt een losse Text gele strepen: dus een volle stijl.
          child: Text(
            woord,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
              fontSize: 13,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: kTekst,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      );
}
