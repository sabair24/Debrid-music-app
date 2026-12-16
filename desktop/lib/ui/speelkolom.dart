/// De staande kolom van Nu speelt (gsm, iPad staand, een smal pc-venster): de kop, de hoes, en alles onder de hoes.
///
/// **Waarom dit geen gewone `Column` meer is (Saber, 16-12-2026).** Die kolom had alleen `Spacer`s en geen
/// schuifvangnet. Met de radio aan kwamen er twee rijen duimen, "Houden" en "Radio afsluiten" bij, en dan was hij op de
/// S26 275 punten te hoog: de knoppenrij en "Radio afsluiten" vielen onder de rand.
///
/// De volgorde is nu omgekeerd: eerst de kop en de bediening, op hun eigen maat, en de hoes krijgt wat er overblijft —
/// nooit groter dan hij is, en nooit kleiner dan [hoesMinstens]. Past het dan nog niet (een titel van vijf regels), dan
/// wordt de kolom hoger dan het scherm, en kun je schuiven.
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Kleiner wordt de hoes in de staande kolom niet: daaronder herken je hem niet meer, en is schuiven beter. Precies wat
/// er met de radio aan overblijft op een kleine gsm van 360 bij 740.
const double kHoesMinstens = 100;

class SpeelKolom extends StatelessWidget {
  const SpeelKolom({
    super.key,
    required this.boven,
    required this.hoes,
    required this.onder,
    required this.gat,
    required this.deelBoven,
    this.hoesMinstens = kHoesMinstens,
  });

  /// Boven de hoes (de artiest en de plaatnaam), en alles eronder.
  final Widget boven, onder;

  final Widget hoes;

  /// Tussen de hoes en [onder].
  final double gat;

  /// Welk deel van de vrije hoogte er boven [boven] komt; de rest komt onderaan.
  final double deelBoven;

  final double hoesMinstens;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) => SingleChildScrollView(
          // Past alles, dan valt er niets te schuiven en is een veeg naar beneden nog steeds "sluit dit scherm".
          primary: false,
          child: _Kolom(
            hoogte: c.maxHeight,
            gat: gat,
            deelBoven: deelBoven,
            hoesMinstens: hoesMinstens,
            children: [
              boven,
              // Op ware grootte als het past; anders verkleind met alles erop en eraan (de cd, de spiegeling, het
              // vegen).
              FittedBox(fit: BoxFit.scaleDown, child: hoes),
              onder,
            ],
          ),
        ),
      );
}

class _Kolom extends MultiChildRenderObjectWidget {
  const _Kolom({
    required this.hoogte,
    required this.gat,
    required this.deelBoven,
    required this.hoesMinstens,
    required super.children,
  });

  final double hoogte, gat, deelBoven, hoesMinstens;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderKolom(hoogte: hoogte, gat: gat, deelBoven: deelBoven, hoesMinstens: hoesMinstens);

  @override
  void updateRenderObject(BuildContext context, _RenderKolom r) => r
    ..hoogte = hoogte
    ..gat = gat
    ..deelBoven = deelBoven
    ..hoesMinstens = hoesMinstens;
}

class _Plek extends ContainerBoxParentData<RenderBox> {}

class _RenderKolom extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _Plek>, RenderBoxContainerDefaultsMixin<RenderBox, _Plek> {
  _RenderKolom({required double hoogte, required double gat, required double deelBoven, required double hoesMinstens})
      : _hoogte = hoogte,
        _gat = gat,
        _deelBoven = deelBoven,
        _hoesMinstens = hoesMinstens;

  double _hoogte, _gat, _deelBoven, _hoesMinstens;

  set hoogte(double v) => _hoogte = _nieuw(_hoogte, v);
  set gat(double v) => _gat = _nieuw(_gat, v);
  set deelBoven(double v) => _deelBoven = _nieuw(_deelBoven, v);
  set hoesMinstens(double v) => _hoesMinstens = _nieuw(_hoesMinstens, v);

  double _nieuw(double was, double wordt) {
    if (was != wordt) markNeedsLayout();
    return wordt;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Plek) child.parentData = _Plek();
  }

  @override
  void performLayout() {
    final breedte = constraints.maxWidth;
    final boven = firstChild!, hoes = childAfter(boven)!, onder = childAfter(hoes)!;
    final vak = BoxConstraints(maxWidth: breedte);
    boven.layout(vak, parentUsesSize: true);
    onder.layout(vak, parentUsesSize: true);
    final vast = boven.size.height + _gat + onder.size.height;
    hoes.layout(BoxConstraints(maxWidth: breedte, maxHeight: math.max(_hoesMinstens, _hoogte - vast)),
        parentUsesSize: true);
    final nodig = vast + hoes.size.height;
    var y = math.max(0.0, _hoogte - nodig) * _deelBoven;
    void zet(RenderBox kind, double gatErna) {
      (kind.parentData! as _Plek).offset = Offset((breedte - kind.size.width) / 2, y);
      y += kind.size.height + gatErna;
    }

    zet(boven, 0);
    zet(hoes, _gat);
    zet(onder, 0);
    size = constraints.constrain(Size(breedte, math.max(_hoogte, nodig)));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
