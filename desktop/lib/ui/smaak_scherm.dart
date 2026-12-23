/// "Jouw smaak": wat de app van je denkt te weten, en bijsturen (Saber, 23-12-2026: "Zien en bijsturen").
///
/// Artiesten met een balk en waarom ze er staan, je genres en talen, en uit welke jaren je muziek komt. Per artiest en per
/// genre minder, meer of niet meer voorstellen; nog eens tikken zet het terug. Je eigen nummers blijven altijd. Op een gsm staat
/// alles onder elkaar, op een breed scherm de genres en de jaren rechts.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../smaak.dart';
import '../smaak_overzicht.dart';
import '../tv.dart' show isCompact, isTv;
import 'kleuren.dart';

/// Zoveel artiesten meteen; de rest achter "Toon alle".
const int kSmaakMeteen = 20;

/// Vanaf deze breedte staan de genres en de jaren rechts.
const double kSmaakBreed = 900;

/// "jaren 80", en vanaf 2000 voluit: "jaren 00" zegt niemand.
String smaakJaren(int decennium) => decennium < 2000 ? 'jaren ${decennium % 100}' : '$decennium–${decennium + 9}';

class SmaakPagina extends StatefulWidget {
  const SmaakPagina({super.key, required this.laad, required this.zet, this.openArtiest});

  /// Het overzicht van de pc; null als die niet antwoordt of nog te oud is.
  final Future<SmaakOverzicht?> Function() laad;

  /// Bewaar een aanpassing op de pc. [soort]: `artiest` of `hoek`; [v] null: weer gewoon. False: niet gelukt.
  final Future<bool> Function(String soort, String naam, Sturing? v) zet;
  final void Function(String naam)? openArtiest;

  @override
  State<SmaakPagina> createState() => _SmaakPaginaState();
}

class _SmaakPaginaState extends State<SmaakPagina> {
  SmaakOverzicht? _o;
  bool _bezig = true, _alle = false;

  /// Wie al uitstond toen het scherm openging: die staan onderaan bij elkaar. Wie je nu uitzet, blijft staan waar hij staat.
  Set<String> _uit = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_laad());
  }

  Future<void> _laad() async {
    if (mounted) setState(() => _bezig = true);
    SmaakOverzicht? o;
    try {
      o = await widget.laad();
    } catch (_) {/* hieronder: geen antwoord */}
    if (!mounted) return;
    setState(() {
      _bezig = false;
      _o = o;
      _uit = {for (final a in o?.artiesten ?? const <SmaakArtiest>[]) if (a.sturing == Sturing.niet) a.naam};
    });
  }

  Future<void> _zet(String soort, String naam, Sturing? was, Sturing? v) async {
    SmaakOverzicht? met(Sturing? w) => soort == 'artiest' ? _o?.metArtiest(naam, w) : _o?.metHoek(naam, w);
    setState(() => _o = met(v));
    final gelukt = await widget.zet(soort, naam, v).catchError((Object _) => false);
    if (gelukt || !mounted) return;
    setState(() => _o = met(was));
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Je pc antwoordde niet. Je aanpassing is niet bewaard.')));
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    return Scaffold(
      backgroundColor: kAchtergrond,
      appBar: AppBar(backgroundColor: kAchtergrond, title: const Text('Jouw smaak')),
      body: SafeArea(
        child: _bezig && o == null
            ? Center(child: CircularProgressIndicator(color: kAccent))
            : o == null
                ? _leeg('Je pc antwoordde niet, of er staat nog een oudere versie op.', opnieuw: true)
                : o.leeg
                    ? _leeg('Er is nog te weinig om iets over je smaak te zeggen.')
                    : LayoutBuilder(builder: (context, c) => _inhoud(o, c.maxWidth)),
      ),
    );
  }

  Widget _leeg(String tekst, {bool opnieuw = false}) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tekst, style: TextStyle(color: kGedempt, fontSize: 15)),
          if (opnieuw) ...[
            const SizedBox(height: 14),
            OutlinedButton(autofocus: isTv, onPressed: _laad, child: const Text('Opnieuw')),
          ],
        ]),
      );

  Widget _inhoud(SmaakOverzicht o, double breedte) {
    final gewoon = [for (final a in o.artiesten) if (!_uit.contains(a.naam)) a];
    final uit = [for (final a in o.artiesten) if (_uit.contains(a.naam)) a];
    final top = gewoon.fold(1.0, (m, a) => a.gewicht > m ? a.gewicht : m);
    final toon = _alle ? gewoon : gewoon.take(kSmaakMeteen).toList();
    final artiesten = SliverList.list(children: [
      _kop('Artiesten'),
      for (final (i, a) in toon.indexed) _artiest(a, top, eerste: i == 0),
      if (toon.length < gewoon.length)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextButton(
                key: const ValueKey('smaak-alle'),
                onPressed: () => setState(() => _alle = true),
                child: Text('Toon alle ${gewoon.length}')),
          ),
        ),
      if (uit.isNotEmpty) ...[
        _kop('Niet meer voorgesteld'),
        for (final a in uit) _artiest(a, top),
      ],
    ]);
    final stijlen = [for (final h in o.hoeken) if (!h.taal) h], talen = [for (final h in o.hoeken) if (h.taal) h];
    final rest = SliverList.list(children: [
      if (stijlen.isNotEmpty) _kop('Genres'),
      for (final h in stijlen) _hoek(h),
      if (talen.isNotEmpty) _kop('Talen'),
      for (final h in talen) _hoek(h),
      if (o.jaren.isNotEmpty) _kop('Jaren'),
      for (final e in o.jaren.entries) _jaar(e.key, e.value, o.jaren.values.fold(1, (m, n) => n > m ? n : m)),
    ]);
    final breed = breedte >= kSmaakBreed;
    final zij = breed ? 28.0 : 16.0;
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(zij, 4, zij, 0),
        sliver: SliverToBoxAdapter(child: _uitleg(o)),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(zij, 0, zij, 32),
        sliver: breed
            ? SliverCrossAxisGroup(slivers: [
                SliverCrossAxisExpanded(flex: 3, sliver: artiesten),
                const SliverConstrainedCrossAxis(maxExtent: 48, sliver: SliverToBoxAdapter(child: SizedBox(width: 48))),
                SliverCrossAxisExpanded(flex: 2, sliver: rest),
              ])
            : SliverMainAxisGroup(slivers: [artiesten, rest]),
      ),
    ]);
  }

  Widget _uitleg(SmaakOverzicht o) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            'Hierop kiest de app wat ze je voorstelt: in Ontdek, Aanbevolen, Nieuwe releases en “Zeg wat je wil horen”. '
            'Je eigen nummers blijven altijd, wat je hier ook kiest.',
            style: TextStyle(color: kGedempt, fontSize: 14, height: 1.35)),
        if (o.melding.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, size: 17, color: kGedempt),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(o.melding,
                      key: const ValueKey('smaak-melding'), style: TextStyle(color: kGedempt, fontSize: 13, height: 1.35))),
            ]),
          ),
      ]);

  Widget _kop(String t) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 6),
        child: Text(t, style: TextStyle(color: kTekst, fontSize: 18, fontWeight: FontWeight.w700)),
      );

  Widget _balk(double deel, {bool uit = false}) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          // De volle breedte: anders is de hele balk maar zo lang als het gevulde deel, en zie je niet waarvan het een deel is.
          width: double.infinity,
          height: 6,
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: kVerzonken)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: deel.clamp(0.02, 1.0),
              child: SizedBox.expand(child: ColoredBox(color: uit ? kLijn : kAccent)),
            ),
          ]),
        ),
      );

  Widget _regel({required Widget tekst, required Widget knoppen, Widget? onder}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: tekst), const SizedBox(width: 10), knoppen]),
          ?onder,
        ]),
      );

  Widget _artiest(SmaakArtiest a, double top, {bool eerste = false}) {
    final uit = a.sturing == Sturing.niet;
    final open = widget.openArtiest;
    Widget naam = Text(a.naam,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: uit ? kGedempt : kTekst, fontSize: 15.5, fontWeight: FontWeight.w600));
    if (open != null && !isTv) {
      naam = InkWell(borderRadius: BorderRadius.circular(4), onTap: () => open(a.naam), child: naam);
    }
    final reden = Text(a.reden, style: TextStyle(color: kGedempt, fontSize: 12.5, height: 1.25));
    // Op een gsm de reden onder de knoppen door: ernaast paste ze niet en viel het einde weg.
    final smal = isCompact(context);
    return _regel(
      tekst: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        naam,
        const SizedBox(height: 5),
        _balk(a.gewicht / top, uit: uit),
        if (!smal) ...[const SizedBox(height: 4), reden],
      ]),
      onder: smal ? reden : null,
      knoppen: _knoppen('artiest', a.naam, a.naam, a.sturing, eerste: eerste),
    );
  }

  Widget _hoek(SmaakHoek h) => _regel(
        tekst: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
                child: Text(h.naam,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: h.sturing == Sturing.niet ? kGedempt : kTekst, fontSize: 15))),
            Text(h.deel == 0 ? '< 1%' : '${h.deel}%', style: TextStyle(color: kGedempt, fontSize: 12.5)),
          ]),
          const SizedBox(height: 5),
          _balk(h.deel / 100, uit: h.sturing == Sturing.niet),
        ]),
        knoppen: _knoppen('hoek', h.hoek, h.naam, h.sturing),
      );

  Widget _jaar(int decennium, int deel, int top) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(
              width: MediaQuery.textScalerOf(context).scale(86),
              child: Text(smaakJaren(decennium), style: TextStyle(color: kTekst, fontSize: 14))),
          Expanded(child: _balk(deel / top)),
          SizedBox(
              width: MediaQuery.textScalerOf(context).scale(44),
              child: Text('$deel%', textAlign: TextAlign.right, style: TextStyle(color: kGedempt, fontSize: 12.5))),
        ]),
      );

  Widget _knoppen(String soort, String sleutel, String naam, Sturing? nu, {bool eerste = false}) {
    Widget knop(Sturing v, IconData icoon, String tip) {
      final aan = nu == v;
      return Semantics(
        selected: aan,
        child: IconButton(
          key: ValueKey('smaak-$soort-$sleutel-${v.name}'),
          autofocus: isTv && eerste && v == Sturing.minder,
          tooltip: aan ? '$tip (tik om terug te zetten)' : tip,
          constraints: const BoxConstraints.tightFor(width: 42, height: 42),
          padding: EdgeInsets.zero,
          iconSize: 20,
          // Op een tv paars met de selectie erop, zoals elke pictogramknop. Een knop die aanstaat is al paars: daar draaien
          // de kleuren om, anders zie je niet dat je erop staat.
          style: ButtonStyle(
            backgroundColor: aan
                ? WidgetStateProperty.resolveWith(
                    (s) => isTv && s.contains(WidgetState.focused) ? Colors.white : kAccent)
                : null,
            foregroundColor: WidgetStateProperty.resolveWith((s) {
              final op = isTv && s.contains(WidgetState.focused);
              return aan ? (op ? kAccent : Colors.white) : (op ? kPaarsOpGlas : kGedempt);
            }),
          ),
          onPressed: () => unawaited(_zet(soort, sleutel, nu, aan ? null : v)),
          icon: Icon(icoon),
        ),
      );
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [
      knop(Sturing.minder, Icons.remove_rounded, 'Minder'),
      knop(Sturing.meer, Icons.add_rounded, 'Meer'),
      knop(Sturing.niet, Icons.block_rounded, 'Niet meer voorstellen'),
    ]);
  }
}
