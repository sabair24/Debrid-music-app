// De tekst in de kop van een artiestpagina op een tv: de naam of het logo, de feiten en de knoppen, in een eigen kolom links.
//
// Apart, zodat "Kop aanpassen" precies dezelfde kolom tekent. Dat voorbeeld toonde voor de tv alleen de naam, en dan zie je niet
// dat de feiten over een gezicht lopen (Saber, 19-12-2026: "die tekst gaat toch niet over de artiesten lopen?").
import 'package:material_ui/material_ui.dart';

import '../tv.dart' show TekstLink, kTvOverscan, tvLinkStijl;
import 'kleuren.dart';
import 'kopfoto.dart' show kTvTekstTot;
import 'kopnaam.dart';
import 'kopwaas.dart' show kopMarge;
import 'typografie.dart';

/// Hoeveel een tv alle tekst vergroot (zie de `MediaQuery` in main.dart): het voorbeeld op de pc moet dat nadoen.
const double kTvTekstSchaal = 1.35;

/// Hoe ver onder de zwevende balk de tekst begint: op de hoogte van de terugknop.
const double kTvTekstBoven = 18;

/// Wat er onder de naam staat.
typedef TvFeiten = ({String? soort, String? bibliotheek, List<String> genres, List<String> groepen, bool zijnLeden});

/// Hoe breed de tekst op een tv van [breedte] mag zijn: van de kantlijn tot net voor de foto ([kTvTekstTot]).
double tvTekstBreed(double breedte) => breedte * kTvTekstTot - kopMarge(breedte, tv: true);

/// Hoe breed [tekst] op één regel is.
double _breed(String tekst, TextStyle stijl, TextScaler schaal) {
  final p = TextPainter(
      text: TextSpan(text: tekst, style: stijl), textDirection: TextDirection.ltr, textScaler: schaal, maxLines: 1)
    ..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// De letters van de naam op een tv: [kTvArtiestNaam] als hij in [breedte] op één regel past, anders kleiner tot hij in twee
/// regels past. De kolom is smaller dan de kop was, en een naam van drie of vier regels duwt Radio onder de spelerbalk.
///
/// [basis] is de tekststijl van de pagina, met het lettertype erin: anders wordt er in een ander lettertype gemeten dan getekend.
double tvNaamGrootte(String naam, double breedte, TextScaler schaal, TextStyle basis) {
  bool past(double maat, int regels) {
    final stijl = basis.merge(kopNaamStijl(maat)), inspring = maat * .52;
    final r = naamRegels(naam, stijl, breedte, inspring: inspring, schaal: schaal);
    return r.length <= regels &&
        [for (var i = 0; i < r.length; i++) _breed(r[i], stijl, schaal) + (i == 0 ? 0 : inspring) <= breedte].every((p) => p);
  }

  if (past(kTvArtiestNaam, 1)) return kTvArtiestNaam;
  for (var maat = 36.0; maat > 24; maat -= 2) {
    if (past(maat, 2)) return maat;
  }
  return 24;
}

/// De kolom zelf. [feiten] null: de plaats ervan, zonder iets te beweren (het voorbeeld bij een foto die je nog kiest).
class TvKopTekst extends StatelessWidget {
  const TvKopTekst({
    super.key,
    required this.breedte,
    required this.naam,
    required this.feiten,
    this.echteNaam,
    this.onGroep,
    this.knoppen = const [],
  });

  /// Hoe breed het scherm is.
  final double breedte;

  /// De naam in letters, of het logo.
  final Widget naam;
  final TvFeiten? feiten;
  final String? echteNaam;
  final void Function(String)? onGroep;
  final List<Widget> knoppen;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: tvTekstBreed(breedte),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.only(left: 10 + kTvOverscan.left + 44 + 12 - kopMarge(breedte, tv: true)),
              // Op een tv de echte naam op deze regel, naast de terugknop, en niet onder de
              // naam. Daar kostte hij 31 punten, en bij een naam van twee regels ("MICHAEL /
              // JACKSON", met "Michael Joseph Jackson" eronder) stond Radio daardoor bij het
              // openen half onder de spelerbalk (Shield, 17-10-2026) — terwijl de keuze was:
              // alles van de kop in één scherm. Zonder echte naam een lege regel: de naam hoort
              // onder de terugknop, niet ernaast.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(echteNaam?.trim() ?? '', maxLines: 1, style: kOpschrift),
              ),
            ),
            // Zestien en niet tien: de letters van de naam raakten de terugknop.
            const SizedBox(height: 16),
            naam,
            const SizedBox(height: 8),
            if (feiten case final f?) _Feiten(f, onGroep) else const _Plaats(),
            if (knoppen.isNotEmpty) ...[
              // Krap, net als de ruimte onder de naam: Radio hoort boven de spelerbalk (tv_kop_past_test).
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: knoppen),
            ],
          ],
        ),
      );
}

/// Zonder de kopjes "Soort", "In je bibliotheek" en "Genre": in een smalle kolom kostten die elk een regel.
class _Feiten extends StatelessWidget {
  const _Feiten(this.f, this.onGroep);

  final TvFeiten f;
  final void Function(String)? onGroep;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final schaal = MediaQuery.textScalerOf(context);
        final dik = kTekstNormaal.copyWith(fontSize: 13.5);
        final gewoon = dik.copyWith(fontWeight: FontWeight.w500);
        final basis = DefaultTextStyle.of(context).style;
        bool past(String tekst, TextStyle stijl) => _breed(tekst, basis.merge(stijl), schaal) <= c.maxWidth;

        final soort = f.soort?.trim() ?? '', bibliotheek = f.bibliotheek?.trim() ?? '';
        final samen = [soort, bibliotheek].where((t) => t.isNotEmpty).join(' · ');
        // Op één regel als het past, anders elk op de zijne: middenin afgebroken stond er "8 albums · 75" boven "nummers".
        final regels = past(samen, dik) ? [samen] : [soort, bibliotheek];
        // Zoveel genres als er op één regel passen, hoogstens drie.
        var genres = f.genres.take(3).toList();
        while (genres.length > 1 && !past(genres.join(' · '), gewoon)) {
          genres = genres.sublist(0, genres.length - 1);
        }
        // Zoveel groepen als er op twee regels passen: met drie lange namen werden het er drie, en dan zakt Radio te laag.
        final kop = f.zijnLeden ? 'Leden' : 'Ook in';
        final groepen = <String>[];
        var rij = 1, x = _breed(kop, basis.merge(gewoon), schaal);
        for (final g in f.groepen.take(3)) {
          final w = _breed(g, basis.merge(dik), schaal);
          if (x + 12 + w > c.maxWidth) {
            if (++rij > 2) break;
            x = w;
          } else {
            x += 12 + w;
          }
          groepen.add(g);
        }
        Widget regel(String tekst, TextStyle stijl) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(tekst, maxLines: 1, overflow: TextOverflow.ellipsis, style: stijl),
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in regels)
              if (r.isNotEmpty) regel(r, dik),
            if (genres.isNotEmpty) regel(genres.join(' · '), gewoon),
            if (groepen.isNotEmpty)
              Wrap(spacing: 12, runSpacing: 1, children: [
                Text(kop, style: gewoon.copyWith(color: kGedempt)),
                for (final g in groepen)
                  // Niet zelf schuiven: de kop gaat in zijn geheel naar boven zodra de selectie erin komt (zie de
                  // artiestpagina).
                  TekstLink(
                    onPressed: onGroep == null ? null : () => onGroep!(g),
                    schuifInBeeld: false,
                    // Grijs tot hij de selectie heeft: de volle kleur met een dikke lijn is dan het verschil.
                    bouw: (gekozen) => Text(g,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tvLinkStijl(
                            dik.copyWith(
                                color: kGedempt, decoration: TextDecoration.underline, decorationColor: kLinkLijn),
                            gekozen)),
                  ),
              ]),
          ],
        );
      });
}

class _Plaats extends StatelessWidget {
  const _Plaats();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final b in const [300.0, 190.0, 260.0])
          Container(
            width: b,
            height: 11,
            margin: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(color: kGedempt.withValues(alpha: .45), borderRadius: BorderRadius.circular(6)),
          ),
      ]);
}
