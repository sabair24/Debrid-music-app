/// Een liedje zoeken op de artiestenpagina: het zoekveld, de regel met het gevonden liedje en de tegels met de platen waar
/// het op staat (Saber, 30-12-2026). Wat er gevonden wordt, staat in `artiest_liedjes.dart`; de pagina zelf in main.dart
/// (`_ArtistBrowsePageState`) zet de stukken neer.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../artiest_liedjes.dart';
import '../artiest_liedjes_dienst.dart';
import '../tv.dart' show Pressable, TekstLink, isTv, tvLinkStijl;
import 'kleuren.dart';
import 'typografie.dart';
import 'zoek_paneel.dart' show TvZoekVenster;

/// Eigen platen, zoals [metEigen] ze wil.
typedef EigenPlaat = ({
  String titel,
  int? jaar,
  bool single,
  Iterable<({String titel, int nummer, int seconden})> nummers,
});

/// Wat er op één artiestenpagina gezocht wordt, en wat eruit komt.
class LiedjeZoeker extends ChangeNotifier {
  LiedjeZoeker({ArtiestLiedjesDienst? Function()? dienst}) : _dienst = dienst ?? (() => ArtiestLiedjesDienst.vast);

  final ArtiestLiedjesDienst? Function() _dienst;
  final tekst = TextEditingController();
  final veld = FocusNode(debugLabel: 'liedje zoeken');

  String _naam = '';
  String _q = '';
  String? _gekozen;
  ValueListenable<LiedjesStand>? _volgt;
  bool _weg = false;

  /// Er is om het zoekveld gevraagd, ook als de discografie nog laadt.
  bool open = false;

  /// "Live en remixen" staat open. Standaard dicht (Saber: "ingeklapt").
  bool andersOpen = false;

  /// Er wordt gezocht: de discografie maakt plaats voor de platen met dit liedje.
  bool get actief => _q.trim().isNotEmpty;
  String get zoekt => _q.trim();
  LiedjesStand get stand => _volgt?.value ?? const LiedjesStand();

  /// Iemand gaat zoeken bij [naam]: halen wat er nog niet is, met voorrang.
  void begin(String naam) {
    final d = _dienst();
    if (d == null) return;
    final v = d.volg(naam, voorrang: true);
    if (naam == _naam && identical(v, _volgt)) return;
    _naam = naam;
    _volgt?.removeListener(_nieuws);
    _volgt = v..addListener(_nieuws);
    _nieuws();
  }

  /// Nog eens, nadat MusicBrainz zweeg.
  void opnieuw() {
    if (_naam.isNotEmpty) begin(_naam);
  }

  void toon() {
    if (open) return;
    open = true;
    notifyListeners();
  }

  void typ(String q) {
    if (q == _q) return;
    _q = q;
    // Een ander woord is een andere vraag: weer het beste eerst.
    _gekozen = null;
    andersOpen = false;
    notifyListeners();
  }

  /// Zoeken naar [q], en van wat er past [sleutel] kiezen.
  void neem(String q, String sleutel) {
    if (tekst.text != q) tekst.text = q;
    _q = q;
    _gekozen = sleutel;
    andersOpen = false;
    open = true;
    notifyListeners();
  }

  void kies(String sleutel) {
    if (sleutel == _gekozen) return;
    _gekozen = sleutel;
    andersOpen = false;
    notifyListeners();
  }

  void wisselAnders() {
    andersOpen = !andersOpen;
    notifyListeners();
  }

  void wis() {
    tekst.clear();
    typ('');
  }

  (ArtiestLiedjes?, List<Object>, String)? _bij;
  List<LiedKeuze> _keuzes = const [];

  /// Wat past bij wat er getypt is. [eigenVersie]: verandert dit, dan zijn je eigen platen veranderd.
  List<LiedKeuze> keuzes(Iterable<EigenPlaat> Function() eigen, List<Object> eigenVersie) {
    final lijst = stand.lijst;
    final b = _bij;
    if (b != null && identical(b.$1, lijst) && identical(b.$2, eigenVersie) && b.$3 == _q) return _keuzes;
    if (b == null || !identical(b.$1, lijst) || !identical(b.$2, eigenVersie)) _samen = metEigen(lijst, eigen());
    _bij = (lijst, eigenVersie, _q);
    return _keuzes = zoekLiedjes(_samen!, _q);
  }

  ArtiestLiedjes? _samen;

  LiedKeuze? gekozenUit(List<LiedKeuze> l) => l.where((k) => k.sleutel == _gekozen).firstOrNull ?? l.firstOrNull;

  void _nieuws() {
    if (!_weg) notifyListeners();
  }

  @override
  void dispose() {
    _weg = true;
    _volgt?.removeListener(_nieuws);
    tekst.dispose();
    veld.dispose();
    super.dispose();
  }
}

/// Wat er te zeggen valt over het ophalen, of null als er niets te zeggen is.
String? liedMelding(LiedjesStand s, String artiest, String zoekt, {required bool gevonden}) {
  final deel = s.totaal > 0 ? '${s.klaar} van ${s.totaal} uitgaven bekeken' : null;
  if (s.bezig) {
    if (deel == null) return s.lijst == null ? 'De platen van $artiest nakijken…' : null;
    return gevonden ? 'Nog bezig: $deel.' : 'Nog niet gevonden: $deel.';
  }
  if (s.mislukt) return 'MusicBrainz antwoordt nu niet${deel == null ? '' : ' ($deel)'}.';
  if (gevonden) return null;
  if (s.onbekend) return 'MusicBrainz kent de platen van $artiest niet.';
  return 'Geen liedje van $artiest dat op “$zoekt” lijkt.';
}

/// Het zoekveld naast (of op een gsm onder) de kop van de discografie. Dezelfde vorm als de sorteerpil ernaast.
class LiedZoekVeld extends StatelessWidget {
  const LiedZoekVeld({super.key, required this.zoeker, required this.opBegin, this.achter});
  final LiedjeZoeker zoeker;

  /// Er wordt in getikt: beginnen met halen.
  final VoidCallback opBegin;

  /// Het kruisje, met wat er verder achteraan hoort (de microfoon).
  final Widget? Function(Widget? kruisje)? achter;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([zoeker.tekst, zoeker.veld]),
    builder: (context, _) {
      final kruisje = zoeker.tekst.text.isEmpty
          ? null
          : IconButton(
              key: const ValueKey('liedje-wis'),
              tooltip: 'Alle platen tonen',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              icon: Icon(Icons.close_rounded, size: 17, color: kGedempt),
              onPressed: () {
                zoeker.wis();
                zoeker.veld.unfocus();
              },
            );
      OutlineInputBorder rand(Color k) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: k),
      );
      return SizedBox(
        height: 36,
        child: TextField(
          key: const ValueKey('liedje-veld'),
          controller: zoeker.tekst,
          focusNode: zoeker.veld,
          textInputAction: TextInputAction.search,
          onTap: opBegin,
          onChanged: (q) {
            opBegin();
            zoeker.typ(q);
          },
          onSubmitted: (_) => zoeker.veld.unfocus(),
          style: TextStyle(fontSize: 13, color: kInkt),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            hintText: 'Liedje zoeken',
            hintStyle: TextStyle(fontSize: 13, color: kGedempt),
            prefixIcon: Icon(Icons.search_rounded, size: 17, color: kGedempt),
            prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 34),
            suffixIcon: achter == null ? kruisje : achter!(kruisje),
            suffixIconConstraints: const BoxConstraints(minHeight: 34),
            filled: true,
            fillColor: kInkt.withValues(alpha: .06),
            border: rand(kInkt.withValues(alpha: .12)),
            enabledBorder: rand(kInkt.withValues(alpha: .12)),
            focusedBorder: rand(kInkt.withValues(alpha: .34)),
          ),
        ),
      );
    },
  );
}

/// Past er meer dan één liedje, dan kies je hier welk. Het beste staat vooraan en is gekozen.
class LiedKeuzes extends StatelessWidget {
  const LiedKeuzes({super.key, required this.keuzes, required this.gekozen, required this.opKies});
  final List<LiedKeuze> keuzes;
  final LiedKeuze? gekozen;
  final ValueChanged<LiedKeuze> opKies;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final k in keuzes)
        Pressable(
          key: ValueKey('liedje-keuze-${k.sleutel}'),
          onPressed: () => opKies(k),
          scaleOnFocus: false,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              color: kInkt.withValues(alpha: k.sleutel == gekozen?.sleutel ? .92 : .06),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: kInkt.withValues(alpha: .12)),
            ),
            child: Text(
              '${k.titel} · ${k.platen.length}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: k.sleutel == gekozen?.sleutel ? kAchtergrond : kInkt,
              ),
            ),
          ),
        ),
    ],
  );
}

/// Het gevonden liedje: spelen, op hoeveel platen het staat, en downloaden of het vinkje.
class LiedRegel extends StatelessWidget {
  const LiedRegel({super.key, required this.keuze, required this.speel, required this.haal, this.heb = false});
  final LiedKeuze keuze;

  /// De knop om te spelen, en die om te downloaden (die toont ook de voortgang).
  final Widget speel, haal;
  final bool heb;

  @override
  Widget build(BuildContext context) => Row(
    key: const ValueKey('liedje-regel'),
    children: [
      // De knop heeft lucht om zich heen; zo staat het driehoekje zelf op de linkerlijn van de pagina.
      if (isTv) ...[
        speel,
        const SizedBox(width: 8),
      ] else
        Transform.translate(offset: const Offset(-13, 0), child: speel),
      // Niet breder dan zijn tekst: ⬇ hoort erachter te staan, niet aan de andere kant van een breed scherm.
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              keuze.titel,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: kTekstNormaal.copyWith(fontSize: 19, fontWeight: FontWeight.w700, color: kInkt, height: 1.15),
            ),
            const SizedBox(height: 3),
            Text(
              [liedZin(keuze), if (heb) 'in je bibliotheek'].join(' · '),
              style: TextStyle(fontSize: 12.5, color: kGedempt),
            ),
          ],
        ),
      ),
      const SizedBox(width: 10),
      haal,
    ],
  );
}

/// Eén plaat waar het liedje op staat: de hoes, de titel, en twee regels (jaar en lengte; waar het op de plaat staat).
class LiedTegel extends StatelessWidget {
  const LiedTegel({
    super.key,
    required this.titel,
    required this.regels,
    required this.hoes,
    required this.opTik,
    this.speciaal = false,
    this.heb = false,
    this.haal,
    this.opMenu,
  });
  final String titel;
  final (String, String) regels;
  final Widget Function(double maat) hoes;
  final VoidCallback opTik;

  /// Niet op elke uitgave van deze plaat.
  final bool speciaal;
  final bool heb;

  /// De knop om het liedje op deze plaat te zetten; null als je het al hebt.
  final Widget? haal;
  final void Function(Offset? bij)? opMenu;

  /// Wat er onder de hoes komt, bij deze tekstgrootte.
  static double onder(BuildContext context) => 8 + MediaQuery.textScalerOf(context).scale(52);

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: opTik,
    onLongPress: opMenu == null ? null : () => opMenu!(null),
    onSecondaryTap: opMenu,
    borderRadius: BorderRadius.circular(12),
    ringOnFocus: false,
    schaduwOpFocus: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (_, c) => Stack(
              children: [
                hoes(c.maxWidth),
                if (speciaal)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Tooltip(
                      message:
                          'Dit liedje staat niet op elke uitgave van deze plaat. Een tik opent een uitgave waar het op staat.',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .62),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text('Speciale uitgave', style: TextStyle(fontSize: 9.5, color: Colors.white)),
                      ),
                    ),
                  ),
                if (heb)
                  Positioned(
                    right: 5,
                    top: 5,
                    child: Container(
                      key: const ValueKey('liedje-heb'),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: kAchtergrond.withValues(alpha: .72), shape: BoxShape.circle),
                      child: Icon(Icons.check_circle_rounded, size: 15, color: kAccent2),
                    ),
                  )
                else if (haal != null)
                  // Onderaan: op de meeste hoezen staat de titel bovenaan.
                  Positioned(right: 1, bottom: 1, child: haal!),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          titel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        Text(
          regels.$1,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: kGedempt, fontSize: 11),
        ),
        Text(
          regels.$2,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: kGedempt, fontSize: 11),
        ),
      ],
    ),
  );
}

/// Een onderstreepte link in dit stuk van de pagina, zoals "Toon alle 23" bij de discografie.
class LiedLink extends StatelessWidget {
  const LiedLink(this.tekst, this.doen, {super.key});
  final String tekst;
  final VoidCallback doen;

  // Niet breder dan zijn tekst: over de hele breedte zocht de afstandsbediening "omlaag" vanaf het midden van het scherm,
  // en dan sprong de selectie naar de derde plaat.
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: TekstLink(
      onPressed: doen,
      bouw: (gekozen) => Text(
        tekst,
        style: tvLinkStijl(
          kTekstNormaal.copyWith(
            fontSize: 12.5,
            color: isTv ? kGedempt : null,
            decoration: TextDecoration.underline,
            decorationColor: kLinkLijn,
          ),
          gekozen,
        ),
      ),
    ),
  );
}

/// Het zoekvenster op de Shield: typen op het toetsenbord van de tv, en daaronder de liedjes die passen. Kiezen sluit
/// het, en dan filtert de discografie. Geeft terug wat er getypt was en welk liedje het werd.
class LiedZoekVenster extends StatefulWidget {
  const LiedZoekVenster({
    super.key,
    required this.zoeker,
    required this.artiest,
    required this.keuzes,
    required this.kleur,
  });
  final LiedjeZoeker zoeker;
  final String artiest;
  final List<LiedKeuze> Function() keuzes;
  final Color kleur;

  @override
  State<LiedZoekVenster> createState() => _LiedZoekVensterState();
}

class _LiedZoekVensterState extends State<LiedZoekVenster> {
  final _eerste = FocusNode(debugLabel: 'eerste liedje');
  late final _veld = FocusNode(
    debugLabel: 'liedje typen',
    onKeyEvent: (_, e) {
      if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      return _naarEerste() ? KeyEventResult.handled : KeyEventResult.ignored;
    },
  );

  bool _naarEerste() {
    if (_eerste.context == null) return false;
    _eerste.requestFocus();
    return true;
  }

  @override
  void dispose() {
    _eerste.dispose();
    _veld.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TvZoekVenster(
    titel: 'Liedje van ${widget.artiest}',
    kleur: widget.kleur,
    acties: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuleren'))],
    child: ListenableBuilder(
      listenable: widget.zoeker,
      builder: (context, _) {
        final z = widget.zoeker;
        final lijst = z.actief ? widget.keuzes() : const <LiedKeuze>[];
        final melding = z.actief ? liedMelding(z.stand, widget.artiest, z.zoekt, gevonden: lijst.isNotEmpty) : null;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('liedje-veld'),
              controller: z.tekst,
              focusNode: _veld,
              autofocus: true,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                hintText: 'Titel van het liedje…',
                hintStyle: TextStyle(color: kGedempt),
              ),
              textInputAction: TextInputAction.search,
              onChanged: z.typ,
              onSubmitted: (_) => _naarEerste(),
            ),
            if (melding != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(melding, style: TextStyle(fontSize: 12.5, color: kGedempt)),
              ),
            if (lijst.isNotEmpty)
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 8),
                  children: [
                    for (final (i, k) in lijst.indexed)
                      Pressable(
                        key: ValueKey('liedje-keuze-${k.sleutel}'),
                        focusNode: i == 0 ? _eerste : null,
                        scaleOnFocus: false,
                        onPressed: () => Navigator.pop(context, (z.tekst.text, k.sleutel)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  k.titel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: kInkt),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                '${k.platen.length} ${k.platen.length == 1 ? 'plaat' : 'platen'}',
                                style: TextStyle(fontSize: 12, color: kGedempt),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
