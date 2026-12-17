/// Een rij tegels die op een tv onthoudt waar je stond.
///
/// **Waarom.** Saber, 16-10-2026, koos "waar je in die rij was", zoals Netflix: kom je van boven of
/// van onder een rij binnen, dan land je op de hoes waar je de vorige keer in die rij stond, en de
/// eerste keer op de eerste. Flutters richtingsnavigatie neemt de hoes die het dichtst bij de vorige
/// selectie ligt — zo landde je van de knop "Bekijken" op de TWEEDE hoes van "Recent toegevoegd",
/// omdat die knop rechts van het midden stond.
///
/// **Hoe.** Een `Focus` om de rij die zelf nooit de selectie neemt, en die meekijkt met de
/// [FocusManager]. Komt de selectie de rij binnen op een andere hoes dan de onthouden, dan gaat hij
/// daar meteen naartoe — in dezelfde beurt, vóór er een beeld getekend wordt, dus je ziet de eerste
/// landing niet. Buiten een tv is dit gewoon [TvRij.child].
///
/// **Een eigen sleutel (Saber, 17-12-2026).** *"Als ik neerwaarts navigeer bij albums pakt hij nooit de eerste album maar
/// de derde of soms vierde."* Een lijst zonder eigen [PageStorageKey] bewaart zijn plek onder de sleutel van de pagina
/// eromheen. Albums heeft er een, dus begon elke verse rij zo ver naar rechts als de pagina naar beneden stond. Een
/// rij in zo'n pagina krijgt daarom een [TvRij.sleutel]. Daarmee staat ze er ook nog net zo bij als je ver weg was en
/// terugkomt: een lijst gooit een rij die uit beeld is weg, met wat deze rij onthouden had.
library;

import 'package:flutter/widgets.dart';

import '../tv.dart';

class TvRij extends StatefulWidget {
  const TvRij({super.key, this.sleutel, required this.child});

  /// Eigen naam van deze rij binnen de pagina, voor een pagina die zijn plek onthoudt.
  final String? sleutel;

  final Widget child;

  @override
  State<TvRij> createState() => _TvRijState();
}

class _TvRijState extends State<TvRij> {
  final _knoop = FocusNode(debugLabel: 'tv-rij', canRequestFocus: false, skipTraversal: true);

  /// Waar je in deze rij het laatst stond.
  FocusNode? _laatste;

  /// Stond de selectie bij de vorige melding al in deze rij?
  bool _binnen = false;

  @override
  void initState() {
    super.initState();
    if (!isTv) return;
    FocusManager.instance.addListener(_opFocus);
    tvRijen.add(_knoop);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_opFocus);
    tvRijen.remove(_knoop);
    _knoop.dispose();
    super.dispose();
  }

  void _opFocus() {
    if (!mounted) return;
    final hier = FocusManager.instance.primaryFocus;
    final binnen = hier != null && hier.ancestors.contains(_knoop);
    if (binnen && !_binnen) {
      _binnen = true;
      final doel = landingInRij(_knoop, _laatste, bewaard: _bewaard);
      if (doel != null && !identical(doel, hier)) {
        doel.requestFocus();
        return;
      }
    }
    _binnen = binnen;
    if (!binnen) return;
    _laatste = hier;
    if (widget.sleutel == null) return;
    PageStorage.maybeOf(context)?.writeState(context, plekInRij(hier), identifier: 'tv-rij ${widget.sleutel}');
  }

  /// Waar in de rij je het laatst was, als de rij intussen opnieuw gebouwd is ([plekInRij]).
  double? get _bewaard => widget.sleutel == null
      ? null
      : PageStorage.maybeOf(context)?.readState(context, identifier: 'tv-rij ${widget.sleutel}') as double?;

  @override
  Widget build(BuildContext context) {
    final kind = widget.sleutel == null
        ? widget.child
        : KeyedSubtree(key: PageStorageKey<String>('rij ${widget.sleutel}'), child: widget.child);
    return isTv ? Focus(focusNode: _knoop, canRequestFocus: false, skipTraversal: true, child: kind) : kind;
  }
}

/// Het midden van [n] langs de rij, met wat de rij al opzij geschoven is erbij: zo blijft het getal hetzelfde terwijl
/// de rij nog schuift.
double plekInRij(FocusNode n) {
  final ctx = n.context;
  final pos = ctx == null ? null : Scrollable.maybeOf(ctx)?.position;
  final opzij = pos != null && pos.axis == Axis.horizontal && pos.hasPixels ? pos.pixels : 0.0;
  return n.rect.center.dx + opzij;
}

/// Waar de selectie hoort te landen als hij rij [rij] binnenkomt: op [laatste] als die er nog staat, anders op de hoes
/// waar je het laatst was ([bewaard], een [plekInRij]), en de eerste keer op de meest linkse die IN BEELD begint. Een
/// lijst bouwt ook hoezen links buiten beeld; daar landen schoof de rij opzij. Publiek voor de toets.
@visibleForTesting
FocusNode? landingInRij(FocusNode rij, FocusNode? laatste, {double? bewaard}) {
  if (laatste != null && laatste.context != null && laatste.canRequestFocus && laatste.ancestors.contains(rij)) {
    return laatste;
  }
  final kandidaten = [
    for (final n in rij.traversalDescendants)
      if (n is! FocusScopeNode && n.canRequestFocus) n,
  ];
  if (kandidaten.isEmpty) return null;
  if (bewaard != null) {
    double ver(FocusNode n) => (plekInRij(n) - bewaard).abs();
    return kandidaten.reduce((a, b) => ver(b) < ver(a) ? b : a);
  }
  // Bij gelijke stand de bovenste: in een lijst die naar beneden loopt (Ontdek) begint elke regel even ver naar links.
  kandidaten.sort((a, b) {
    final links = a.rect.left.compareTo(b.rect.left);
    return links != 0 ? links : a.rect.top.compareTo(b.rect.top);
  });
  final vak = rij.rect;
  bool inBeeld(FocusNode n) => n.rect.left >= vak.left - 1 && n.rect.bottom > vak.top && n.rect.top < vak.bottom;
  return kandidaten.firstWhere(inBeeld, orElse: () => kandidaten.first);
}
