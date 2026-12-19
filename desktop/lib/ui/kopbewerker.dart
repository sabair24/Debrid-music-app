// "Kop aanpassen": de kop van een artiestpagina zelf uitsnijden, per soort scherm.
//
// Saber, 17-10-2026, in vier antwoorden: de hero "volle breedte, slim uitgesneden, maar ik kan nog
// aanpassen, zelf de hero van hoogte veranderen, bijknippen, in en uit zoomen" — op pc, Mac en iPad,
// "rechtstreeks op de foto" (slepen, scrollen of knijpen om te zoomen, de onderrand slepen voor de
// hoogte, Opslaan en Herstel), "alles per toestel apart", en "op de pc kiezen voor welk scherm" met een
// kader in de vorm van dat scherm.
//
// Wat je hier ziet is dezelfde som als de echte kop ([KopFoto.plekVoor]), in een kader met de maat van
// dat scherm: wat je instelt is wat je daarna op dat toestel ziet.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

import '../artiestfoto.dart' show Fotoplek;
import '../beeldvorm.dart';
import '../fotomaat.dart';
import '../navigatie.dart' show BalkRuimte, binnenNav;
import '../tv.dart' show isCompact, isTv;
import 'kleuren.dart';
import 'kop_logo.dart';
import 'kopfoto.dart';
import 'kopnaam.dart';
import 'kopwaas.dart';
import 'tvkop.dart';
import 'typografie.dart';

/// Het venster waarin de kop staat: de maat, het stuk achter de zwevende balk (of de statusbalk van een gsm), en hoeveel
/// punten de tekst en de knoppen minstens vragen (null = [kopInhoud]).
typedef KopVenster = ({Size maat, double balk, double? inhoud});

/// Het venster van dit toestel, zoals de artiestpagina het ziet. De balk hangt aan de navigator binnen de schil ([binnenNav]);
/// dit venster ligt erbuiten en kan hem dus niet zelf opvragen.
KopVenster kopVensterHier(BuildContext context) {
  final binnen = binnenNav.currentContext;
  final ruimte = binnen == null ? 0.0 : BalkRuimte.van(binnen);
  final balk = ruimte > 0 ? ruimte : (isCompact(context) && !isTv ? MediaQuery.paddingOf(context).top : 0.0);
  return (maat: MediaQuery.sizeOf(context), balk: balk, inhoud: null);
}

/// Het venster van een ANDER soort scherm dan waar je op zit. Een tv is altijd 960 × 540 met een balk van 75 (gemeten). De
/// pc, de Mac en een liggende iPad delen één instelling: daar telt de breedte waarop jij de hoogte instelde, en anders 1440.
/// Een gsm en een iPad rechtop zijn gemeten op die van Saber.
KopVenster kopVensterElders(KopScherm s, KopInstelling? i) => switch (s) {
      KopScherm.pc => (maat: Size(i?.breedte ?? 1440, (i?.breedte ?? 1440) * .625), balk: 64, inhoud: null),
      KopScherm.tv => (maat: const Size(960, 540), balk: 75, inhoud: null),
      KopScherm.gsm => (maat: const Size(411, 890), balk: 37, inhoud: null),
      KopScherm.staand => (maat: const Size(834, 1194), balk: 88, inhoud: null),
    };

/// Hoe groot de kop op elk soort scherm is, in punten — het kader waarin je hem instelt. [balk] is
/// het stuk achter de zwevende balk (de foto loopt erachter door, het brandpunt hoort eronder).
///
/// Uit het venster [hier] als je het scherm bewerkt waar je op zit, met dezelfde som als de echte kop ([kopHoogte]). Dit was
/// één vaste maat per soort, 1440 × 700 voor de pc. Op Sabers scherm van 2560 wordt de foto 2560 breed en de kop even hoog:
/// dan valt er onderaan bijna de helft meer weg dan het voorbeeld liet zien (19-12-2026: "klopt de preview niet met wat het
/// moet worden").
///
/// Op een gsm is het kader sinds 27-10-2026 alleen de foto met de naam erop (`kGsmKopFoto`, 440): de feiten
/// en de knoppen staan daar onder de foto.
({Size maat, double balk, bool smal}) kopKader(KopScherm? s, {KopInstelling? instelling, KopVenster? hier}) {
  if (s == null) return (maat: const Size(360, 360), balk: 0, smal: true);
  final v = hier ?? kopVensterElders(s, instelling);
  final hoog = math.max(
      kopHoogte(s, breedte: v.maat.width, hoogte: v.maat.height, balk: v.balk, instelling: instelling),
      v.inhoud ?? kopInhoud(s, v.maat.width));
  return (maat: Size(v.maat.width, hoog + v.balk), balk: v.balk, smal: s == KopScherm.gsm);
}

String kopSchermNaam(KopScherm? s) => switch (s) {
      null => 'Rondje',
      KopScherm.pc => 'Pc · Mac · iPad',
      KopScherm.tv => 'Tv',
      KopScherm.gsm => 'Gsm',
      KopScherm.staand => 'iPad rechtop',
    };

/// Waar een foto voor is, in gewone woorden.
String fotoplekNaam(Fotoplek p) => switch (p) {
      Fotoplek.alle => 'Overal',
      Fotoplek.breed => 'Pc · Mac · tv',
      Fotoplek.staand => 'Gsm · iPad rechtop',
      Fotoplek.rond => 'Rondje',
    };

/// De kleur van een oordeel over de maat, naast het woord: kleur alleen zegt niet genoeg.
Color oordeelKleur(FotoOordeel o) => leesbaar(switch (o) {
      FotoOordeel.haarscherp => const Color(0xFF4CC38A),
      FotoOordeel.scherp => const Color(0xFF7FBF6A),
      FotoOordeel.zacht => const Color(0xFFE8A33D),
      FotoOordeel.teKlein => const Color(0xFFE5645A),
    });

/// De bewerker. [huidig] is wat er per scherm bewaard is (null = de app kiest zelf); [bewaar] krijgt
/// per veranderd scherm de nieuwe instelling (null = weer zelf laten kiezen).
class KopBewerker extends StatefulWidget {
  const KopBewerker({
    super.key,
    required this.naam,
    required this.beeld,
    required this.huidig,
    required this.bewaar,
    this.begin = KopScherm.pc,
    this.bronMaat,
    this.logo,
    this.hier,
    this.kopHoog,
    this.feiten,
  })  : bewaarFoto = null,
        plek = Fotoplek.alle,
        vorige = const {},
        huidigRond = null;

  /// Een foto bekijken voor hij bewaard wordt (Saber, 19-12-2026): dezelfde foto op elk scherm en in het rondje, en met één
  /// knop alles bewaard. [vorige] is hoe de kop er met de oude foto uitzag: de uitsnede hoort bij die foto en gaat weg, maar
  /// "toon de naam" en de hoogte horen bij het scherm en blijven.
  const KopBewerker.foto({
    super.key,
    required this.naam,
    required this.beeld,
    required this.bewaarFoto,
    this.huidig = const {},
    this.huidigRond,
    this.vorige = const {},
    this.plek = Fotoplek.alle,
    this.begin = KopScherm.pc,
    this.bronMaat,
    this.logo,
    this.hier,
    this.feiten,
  })  : bewaar = null,
        kopHoog = null;

  /// Het venster waar je op zit, of null: zelf opvragen ([kopVensterHier]).
  final KopVenster? hier;

  /// Hoe hoog de kop op de pagina nu staat, met de balk erbij, als dat bekend is.
  final double? kopHoog;

  /// Wat er op de pagina onder de naam staat. Op een tv staat dat naast de foto: het voorbeeld toont het, zodat je ziet of de
  /// artiest er vrij van staat.
  final TvFeiten? feiten;

  /// Bewaart de foto voor die plek, met de uitsneden (`kop_pc` → waarde, leeg = de app kiest).
  final Future<void> Function(Fotoplek plek, Map<String, String> koppen)? bewaarFoto;
  final Map<KopScherm, KopInstelling?> vorige;
  final KopInstelling? huidigRond;
  final Fotoplek plek;

  final String naam;
  final Uint8List beeld;

  /// Het logo van TheAudioDB, of null. Is er een, dan kies je per scherm of de kop het logo of de naam toont.
  final Uint8List? logo;

  /// De maat uit de kop van het bestand, voor zolang de foto nog niet bekeken is. Zonder deze maat
  /// rekende de bewerker dan met 16:9, en tekende hij een staande foto uitgerekt.
  final Size? bronMaat;
  final Map<KopScherm, KopInstelling?> huidig;
  final Future<void> Function(KopScherm scherm, KopInstelling? instelling)? bewaar;
  final KopScherm begin;

  @override
  State<KopBewerker> createState() => _KopBewerkerState();
}

class _KopBewerkerState extends State<KopBewerker> {
  /// Het scherm dat je bewerkt; null is het rondje.
  late KopScherm? _scherm = _schermen.contains(widget.begin) ? widget.begin : _schermen.first;
  late Fotoplek _plek = widget.plek;

  bool get _foto => widget.bewaarFoto != null;

  List<KopScherm?> get _schermen => !_foto
      ? KopScherm.values
      : switch (_plek) {
          Fotoplek.alle => [...KopScherm.values, null],
          Fotoplek.breed => const [KopScherm.pc, KopScherm.tv],
          Fotoplek.staand => const [KopScherm.gsm, KopScherm.staand],
          Fotoplek.rond => const [null],
        };

  void _kiesPlek(Fotoplek p) => setState(() {
        _plek = p;
        if (!_schermen.contains(_scherm)) _scherm = _schermen.contains(widget.begin) ? widget.begin : _schermen.first;
      });

  /// Wat je hebt veranderd en nog niet bewaard, per scherm. Een sleutel met null = "Herstel".
  final Map<KopScherm?, KopInstelling?> _bewerkt = {};
  FotoBlik? _blik;

  /// Is er naar de foto gekeken? Tot dan weet de app niet waar het gezicht staat, en mag er niets bewaard worden.
  bool _bekeken = false;
  bool _bezig = false;

  @override
  void initState() {
    super.initState();
    _blik = bekendeBlik(widget.beeld);
    _bekeken = _blik != null;
    if (_blik == null) {
      bekijkFoto(widget.beeld).then((b) => b, onError: (Object _) => null).then((b) {
        if (!mounted) return;
        setState(() {
          _blik = b ?? _blik;
          _bekeken = true;
        });
      });
    }
  }

  KopInstelling? _instellingVan(KopScherm? s) {
    if (_bewerkt.containsKey(s)) return _bewerkt[s];
    if (s == null) return widget.huidigRond;
    if (widget.huidig[s] case final i?) return i;
    final oud = widget.vorige[s];
    if (oud == null || !(oud.naam || oud.hoogte != null)) return null;
    final k = _kaderVan(s, oud);
    return _vanzelf(s, k.maat, k.balk, k.smal).met(naam: oud.naam, hoogte: oud.hoogte, breedte: oud.breedte);
  }

  /// Het venster zoals het was toen je opende. Draai je de iPad terwijl dit openstaat, dan bewerk je nog steeds het scherm
  /// waarmee je begon: met de nieuwe maat zou de liggende kop het kader van een staande krijgen.
  late final KopVenster _hier = widget.hier ?? kopVensterHier(context);

  /// Het kader van scherm [s] met instelling [i]: van dit toestel zelf als je daarop zit ([KopBewerker.begin]), en anders zoals
  /// dat soort scherm is.
  ({Size maat, double balk, bool smal}) _kaderVan(KopScherm? s, KopInstelling? i) {
    if (s == null || s != widget.begin) return kopKader(s, instelling: i);
    final v = _hier;
    // De kop op de pagina kan hoger staan dan de foto vraagt, door de tekst en de knoppen erin. Dan is dat de ondergrens.
    double? inhoud = v.inhoud;
    if (widget.kopHoog case final h? when inhoud == null && s != KopScherm.gsm) {
      final gevraagd = kopHoogte(s,
          breedte: v.maat.width, hoogte: v.maat.height, balk: v.balk, instelling: widget.huidig[s]);
      final staat = h - v.balk;
      inhoud = staat > gevraagd + 1 ? staat : math.min(staat, kopInhoud(s, v.maat.width));
    }
    return kopKader(s, instelling: i, hier: (maat: v.maat, balk: v.balk, inhoud: inhoud));
  }

  /// De instelling om mee te beginnen als je gaat slepen: de bewaarde, of anders precies wat de app nu
  /// zelf kiest — zodat de foto bij de eerste beweging niet verspringt.
  KopInstelling _beginVan(KopScherm? s, Size vak, double balk, bool smal) =>
      _instellingVan(s) ?? _vanzelf(s, vak, balk, smal);

  KopInstelling _vanzelf(KopScherm? s, Size vak, double balk, bool smal) {
    final plek = _plekVan(s, vak, balk, smal, null);
    final p = puntOpDoel(vak: vak, plek: plek, doel: doelVan(s, vak, balk, smal));
    final een = KopInstelling(fx: p.x, fy: p.y);
    // Op een tv kiest de app ook kleiner dan vullend ([tvKopPlek]); zonder die maat sprong de foto groot bij de eerste aanraking.
    return een.met(zoom: plek.width / _plekVan(s, vak, balk, smal, een).width);
  }

  /// Waar de foto op scherm [s] komt: dezelfde som als de echte kop en het echte rondje.
  Rect _plekVan(KopScherm? s, Size vak, double balk, bool smal, KopInstelling? i) => KopFoto.plekVoor(
      vak: vak,
      maat: _maat,
      blik: _blik,
      instelling: i,
      smal: smal,
      bovenRand: balk,
      maxSchaal: _grens(s, vak, _maat),
      rond: s == null,
      tv: s == KopScherm.tv);

  static Offset doelVan(KopScherm? s, Size vak, double balk, bool smal) =>
      s == null ? kRondDoel : doelInVak(kopDoel(smal: smal), vak, balk);

  Size get _maat => _blik?.maat ?? widget.bronMaat ?? const Size(16, 9);

  /// De scherptegrens voor het kader van [s] ([scherpteGrens]): op de pc, de Mac en de iPad, zoals de echte
  /// kop; op de gsm en de tv vullend. Hoeveel pixels de echte
  /// kop breed is, komt van dit toestel als je het scherm bewerkt waar je op zit, en is anders een schatting
  /// (een iPad tekent twee pixels per punt).
  double? _grens(KopScherm? s, Size vak, Size maat) {
    if (s == null || s == KopScherm.gsm || s == KopScherm.tv) return null;
    final perPunt = s == widget.begin
        ? MediaQuery.maybeDevicePixelRatioOf(context) ?? 1
        : (s == KopScherm.staand ? 2 : 1);
    final pixels = vak.width * perPunt;
    return scherpteGrens(tot: kScherpTot, bron: widget.bronMaat, maat: maat, vak: vak.width, pixels: pixels);
  }

  void _zet(KopInstelling i) => setState(() => _bewerkt[_scherm] = i);

  /// Een stap met een knop: de foto [richting] op, 3 % van het kader. Op een tv is er geen vinger en geen
  /// muis, en op een gsm is een kleine stap met een knop preciezer dan met je duim.
  void _stap(Offset richting, Size vak, double balk, bool smal) {
    final start = _beginVan(_scherm, vak, balk, smal);
    final plek = _plekVan(_scherm, vak, balk, smal, start)
        .shift(Offset(richting.dx * vak.width * .03, richting.dy * vak.height * .03));
    final p = puntOpDoel(vak: vak, plek: plek, doel: doelVan(_scherm, vak, balk, smal));
    _zet(start.met(fx: p.x, fy: p.y));
  }

  /// Groter of kleiner met een knop, ook kleiner dan vullend (Saber, 27-10-2026: "uitvergroten en verkleinen
  /// hoe ik het wil").
  void _zoomStap(double factor, Size vak, double balk, bool smal) {
    final start = _beginVan(_scherm, vak, balk, smal);
    _zet(start.met(zoom: start.zoom * factor));
  }

  /// Een logo dat de kop kan tonen: alleen met een doorzichtige achtergrond (zie [heeftDoorzichtigheid]).
  Uint8List? get _bruikbaarLogo => switch (widget.logo) {
        final l? when heeftDoorzichtigheid(l) => l,
        _ => null,
      };

  Future<void> _opslaan() async {
    setState(() => _bezig = true);
    try {
      if (widget.bewaarFoto case final bewaar?) {
        await bewaar(_plek, {for (final s in _schermen) kopVakSoort(s): _instellingVan(s)?.schrijf() ?? ''});
      } else {
        for (final MapEntry(key: s, value: i) in _bewerkt.entries) {
          if (s != null && i != widget.huidig[s]) await widget.bewaar!(s, i);
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _bezig = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Niet bewaard: $e')));
    }
  }

  /// Alle schermen naast elkaar, klein, zoals de foto er nu staat. Tik er een aan om hem daar bij te stellen.
  Widget _strook() {
    const hoog = 62.0;
    return SizedBox(
      height: hoog + 24,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final s in _schermen)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: InkWell(
                key: ValueKey('kop-scherm-${s?.name ?? 'rond'}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _scherm = s),
                child: Builder(builder: (_) {
                  final i = _instellingVan(s);
                  final k = _kaderVan(s, i);
                  final vak = k.maat;
                  final schaal = hoog / vak.height;
                  final plek = _plekVan(s, vak, k.balk, k.smal, i);
                  final aan = s == _scherm;
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: vak.width * schaal,
                      height: hoog,
                      foregroundDecoration: BoxDecoration(
                        shape: s == null ? BoxShape.circle : BoxShape.rectangle,
                        borderRadius: s == null ? null : BorderRadius.circular(6),
                        border: Border.all(color: aan ? kAccent : kGedempt.withValues(alpha: .25), width: aan ? 2 : 1),
                      ),
                      child: s == null
                          ? _RondVoorbeeld(beeld: widget.beeld, plek: plek, schaal: schaal)
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: _Voorbeeld(
                                  naam: widget.naam,
                                  beeld: widget.beeld,
                                  plek: plek,
                                  vak: vak,
                                  balk: k.balk,
                                  smal: k.smal,
                                  tv: s == KopScherm.tv,
                                  feiten: widget.feiten,
                                  logo: (i?.naam ?? false) ? null : _bruikbaarLogo,
                                  schaal: schaal),
                            ),
                    ),
                    const SizedBox(height: 5),
                    Text(s == KopScherm.pc && _foto ? 'Pc · Mac' : kopSchermNaam(s),
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(fontSize: 11, height: 1.2, color: aan ? kTekst : kGedempt)),
                  ]);
                }),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _kopToont(KopInstelling? i, Size vak, double balk, bool smal) =>
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Kop toont', style: TextStyle(color: kGedempt, fontSize: 12)),
        for (final metNaam in const [false, true])
          ChoiceChip(
            key: ValueKey(metNaam ? 'kop-toont-naam' : 'kop-toont-logo'),
            label: Text(metNaam ? 'Naam' : 'Logo'),
            selected: (i?.naam ?? false) == metNaam,
            onSelected: (_) => _zet((i ?? _beginVan(_scherm, vak, balk, smal)).met(naam: metNaam)),
          ),
      ]);

  /// "2357 × 2560 · Haarscherp", in de kleur die erbij hoort.
  Widget _maatregel() {
    final m = widget.bronMaat;
    if (m == null) return const SizedBox.shrink();
    final o = fotoOordeel(m.width.round(), m.height.round());
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${m.width.round()} × ${m.height.round()}'),
        if (o != null)
          TextSpan(text: ' · ${o.woord}', style: TextStyle(color: oordeelKleur(o), fontWeight: FontWeight.w600)),
      ]),
      key: const ValueKey('kop-maat'),
      style: TextStyle(color: kGedempt, fontSize: 12.5),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _instellingVan(_scherm);
    final kader = _kaderVan(_scherm, i);
    final vak = kader.maat;
    final veranderd = _foto || _bewerkt.entries.any((e) => e.value != widget.huidig[e.key]);
    final scherm = MediaQuery.sizeOf(context);
    // Een gsm die je dwars houdt: de foto links en de bediening ernaast. Onder elkaar bleef er voor de foto niets over.
    final laag = scherm.height < 520 && scherm.width > scherm.height;
    final krap = scherm.width < 600;

    final titel = Text(_foto ? 'Zo komt hij te staan' : 'Kop aanpassen',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700));
    final wie = Text(widget.naam, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kGedempt));
    final kop = Row(children: [
      if (krap || laag)
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titel, wie]))
      else ...[titel, const SizedBox(width: 12), Expanded(child: wie)],
      IconButton(
          tooltip: 'Sluiten', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop(false)),
    ]);
    final uitleg = Text(
        _foto
            ? 'De app heeft hem al op het gezicht gesneden. Niet goed? Sleep de foto, of maak hem groter of kleiner.'
            : 'Sleep de foto in elke richting, opzij ook voorbij de rand · scroll, knijp of − en + om hem groter '
                'of kleiner te maken · sleep de onderrand voor de hoogte. Elk scherm apart.',
        style: TextStyle(color: kGedempt, fontSize: 12));
    final schermen = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_foto) ...[
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final p in Fotoplek.values)
            ChoiceChip(
              key: ValueKey('foto-plek-${p.name}'),
              label: Text(fotoplekNaam(p)),
              selected: p == _plek,
              onSelected: (_) => _kiesPlek(p),
            ),
        ]),
        const SizedBox(height: 12),
        _strook(),
      ] else
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final s in _schermen)
            ChoiceChip(
              key: ValueKey('kop-scherm-${s!.name}'),
              label: Text(kopSchermNaam(s) + (_instellingVan(s) == null ? '' : ' ·  eigen')),
              selected: s == _scherm,
              onSelected: (_) => setState(() => _scherm = s),
            ),
        ]),
      // Logo of naam, per scherm (Saber, 27-10-2026): alleen als TheAudioDB een bruikbaar logo heeft.
      if (_bruikbaarLogo != null && _scherm != null) ...[
        const SizedBox(height: 8),
        _kopToont(i, vak, kader.balk, kader.smal),
      ],
    ]);
    final beeld = LayoutBuilder(builder: (_, c) {
      // Het kader zo groot als past, met ruimte onder voor de greep van de onderrand.
      final schaal = math.min(c.maxWidth / vak.width, (c.maxHeight - 24) / vak.height).clamp(.05, 1.0);
      return Center(
        child: SizedBox(
          width: vak.width * schaal,
          height: vak.height * schaal + 24,
          child: _Kader(
            key: ValueKey('kop-kader-${_scherm?.name ?? 'rond'}'),
            naam: widget.naam,
            beeld: widget.beeld,
            blik: _blik,
            bronMaat: widget.bronMaat,
            instelling: i,
            vak: vak,
            balk: kader.balk,
            smal: kader.smal,
            tv: _scherm == KopScherm.tv,
            feiten: widget.feiten,
            rond: _scherm == null,
            // Alleen de pc, de Mac en een liggende iPad delen één instelling over heel verschillende breedtes.
            metBreedte: _scherm == KopScherm.pc,
            logo: (i?.naam ?? false) ? null : _bruikbaarLogo,
            maxSchaal: _grens(_scherm, vak, _maat),
            schaal: schaal,
            begin: () => _beginVan(_scherm, vak, kader.balk, kader.smal),
            wijzig: _zet,
          ),
        ),
      );
    });
    final stappen = Wrap(spacing: 2, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      IconButton(
          key: const ValueKey('kop-kleiner'),
          tooltip: 'Kleiner',
          icon: const Icon(Icons.zoom_out_rounded),
          onPressed: () => _zoomStap(1 / 1.1, vak, kader.balk, kader.smal)),
      Text('${((i ?? _beginVan(_scherm, vak, kader.balk, kader.smal)).zoom * 100).round()} %',
          style: TextStyle(color: kGedempt, fontSize: 12)),
      IconButton(
          key: const ValueKey('kop-groter'),
          tooltip: 'Groter',
          icon: const Icon(Icons.zoom_in_rounded),
          onPressed: () => _zoomStap(1.1, vak, kader.balk, kader.smal)),
      const SizedBox(width: 12),
      for (final (sleutel, icoon, tip, richting) in const [
        ('kop-links', Icons.arrow_back_rounded, 'Naar links', Offset(-1, 0)),
        ('kop-omhoog', Icons.arrow_upward_rounded, 'Omhoog', Offset(0, -1)),
        ('kop-omlaag', Icons.arrow_downward_rounded, 'Omlaag', Offset(0, 1)),
        ('kop-rechts', Icons.arrow_forward_rounded, 'Naar rechts', Offset(1, 0)),
      ])
        IconButton(
            key: ValueKey(sleutel),
            tooltip: tip,
            icon: Icon(icoon),
            onPressed: () => _stap(richting, vak, kader.balk, kader.smal)),
    ]);
    final herstel = Row(mainAxisSize: MainAxisSize.min, children: [
      TextButton.icon(
        key: const ValueKey('kop-herstel'),
        icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
        label: const Text('Herstel'),
        // Terug naar wat de app zelf kiest, op de gezichten — voor dit scherm.
        onPressed: i == null ? null : () => setState(() => _bewerkt[_scherm] = null),
      ),
      const SizedBox(width: 6),
      // Krimpt op een gsm, waar de bewerker sinds 27-10-2026 ook opengaat.
      Flexible(
        child: Text(i == null ? 'De app kiest zelf, op de gezichten' : 'Zelf ingesteld',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kGedempt, fontSize: 12)),
      ),
    ]);
    final knoppen = Row(mainAxisSize: MainAxisSize.min, children: [
      TextButton(
          onPressed: () => Navigator.of(context).pop(false), child: Text(_foto ? 'Andere foto' : 'Annuleren')),
      const SizedBox(width: 8),
      FilledButton(
        key: const ValueKey('kop-opslaan'),
        onPressed: veranderd && !_bezig && (!_foto || _bekeken) ? _opslaan : null,
        child: Text(_bezig ? 'Bewaren…' : (_foto ? 'Bewaar' : 'Opslaan')),
      ),
    ]);
    final onder = krap || laag
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            herstel,
            Align(alignment: Alignment.centerRight, child: knoppen),
          ])
        : Row(children: [Expanded(child: Align(alignment: Alignment.centerLeft, child: herstel)), knoppen]);

    return Dialog(
      backgroundColor: kPaneel,
      insetPadding: EdgeInsets.all(krap || laag ? 8 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: math.min(scherm.width - 16, 1100),
        height: math.min(scherm.height - 16, 820),
        child: Padding(
          padding: EdgeInsets.all(krap || laag ? 14 : 20),
          child: laag
              ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: beeld),
                  const SizedBox(width: 14),
                  SizedBox(
                    width: math.min(scherm.width * .46, 380),
                    child: SingleChildScrollView(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        kop,
                        if (_foto) _maatregel(),
                        const SizedBox(height: 10),
                        schermen,
                        stappen,
                        onder,
                      ]),
                    ),
                  ),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    kop,
                    if (_foto) ...[_maatregel(), const SizedBox(height: 4)],
                    uitleg,
                    const SizedBox(height: 14),
                    schermen,
                    const SizedBox(height: 14),
                    Expanded(child: beeld),
                    const SizedBox(height: 10),
                    stappen,
                    const SizedBox(height: 6),
                    onder,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Het kader van één scherm, met de foto erin zoals hij daar komt, en de bediening erop.
class _Kader extends StatefulWidget {
  const _Kader({
    super.key,
    required this.naam,
    required this.beeld,
    required this.blik,
    required this.bronMaat,
    required this.instelling,
    required this.vak,
    required this.balk,
    required this.smal,
    required this.tv,
    required this.feiten,
    required this.rond,
    required this.metBreedte,
    required this.logo,
    required this.maxSchaal,
    required this.schaal,
    required this.begin,
    required this.wijzig,
  });

  final String naam;
  final Uint8List beeld;
  final FotoBlik? blik;
  final Size? bronMaat;
  final KopInstelling? instelling;
  final Size vak;
  final double balk, schaal;
  final bool smal, tv, rond;
  final TvFeiten? feiten;

  /// Bewaar bij een nieuwe hoogte ook de breedte van dit kader ([KopInstelling.breedte]).
  final bool metBreedte;
  final Uint8List? logo;
  final double? maxSchaal;
  final KopInstelling Function() begin;
  final void Function(KopInstelling) wijzig;

  @override
  State<_Kader> createState() => _KaderState();
}

class _KaderState extends State<_Kader> {
  KopInstelling? _start;
  double _startZoom = 1;
  Offset _startPunt = Offset.zero;

  Size get _maat => widget.blik?.maat ?? widget.bronMaat ?? const Size(16, 9);

  Rect _plek(KopInstelling? i) => KopFoto.plekVoor(
      vak: widget.vak,
      maat: _maat,
      blik: widget.blik,
      instelling: i,
      smal: widget.smal,
      bovenRand: widget.balk,
      maxSchaal: widget.maxSchaal,
      rond: widget.rond,
      tv: widget.tv);

  /// De foto verschuiven met [delta] punten op het scherm (dus [delta] / schaal in het kader).
  void _schuif(KopInstelling vanaf, Offset delta) {
    final plek = _plek(vanaf).shift(delta / widget.schaal);
    final doel = widget.rond ? kRondDoel : doelInVak(kopDoel(smal: widget.smal), widget.vak, widget.balk);
    final p = puntOpDoel(vak: widget.vak, plek: plek, doel: doel);
    widget.wijzig(vanaf.met(fx: p.x, fy: p.y));
  }

  void _zoom(double factor) {
    final i = widget.instelling ?? widget.begin();
    widget.wijzig(i.met(zoom: i.zoom * factor));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.schaal;
    final hoog = widget.vak.height * s;
    return Column(children: [
      SizedBox(
        width: widget.vak.width * s,
        height: hoog,
        child: Listener(
          // Scrollen = zoomen (muis en touchpad op de pc en de Mac).
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) _zoom(math.exp(-e.scrollDelta.dy / 600));
          },
          child: GestureDetector(
            key: const ValueKey('kop-foto'),
            behavior: HitTestBehavior.opaque,
            // Eén gebaar voor slepen én knijpen: met één vinger of de muis is de schaal 1.
            onScaleStart: (d) {
              _start = widget.instelling ?? widget.begin();
              _startZoom = _start!.zoom;
              _startPunt = d.focalPoint;
            },
            onScaleUpdate: (d) {
              final start = _start;
              if (start == null) return;
              final metZoom = start.met(zoom: _startZoom * d.scale);
              _schuif(metZoom, d.focalPoint - _startPunt);
            },
            onScaleEnd: (_) => _start = null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: widget.rond
                    ? _RondVoorbeeld(beeld: widget.beeld, plek: _plek(widget.instelling), schaal: s, rand: true)
                    : _Voorbeeld(
                        naam: widget.naam,
                        beeld: widget.beeld,
                        plek: _plek(widget.instelling),
                        vak: widget.vak,
                        balk: widget.balk,
                        smal: widget.smal,
                        tv: widget.tv,
                        feiten: widget.feiten,
                        logo: widget.logo,
                        schaal: s,
                      ),
              ),
            ),
          ),
        ),
      ),
      // De greep van de onderrand: omlaag slepen maakt de kop hoger. Een rondje is altijd even hoog als breed.
      if (!widget.rond)
      MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: GestureDetector(
          key: const ValueKey('kop-onderrand'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => _start = widget.instelling ?? widget.begin(),
          onVerticalDragUpdate: (d) {
            final i = widget.instelling ?? widget.begin();
            // Van de hoogte die je ZIET: een kop kan hoger staan dan ingesteld (de knoppen moeten erin) of lager (het venster).
            final nu = widget.vak.height - widget.balk;
            widget.wijzig(i.met(hoogte: nu + d.delta.dy / s, breedte: widget.metBreedte ? widget.vak.width : null));
          },
          child: SizedBox(
            width: widget.vak.width * s,
            height: 24,
            child: Center(
              child: Container(
                width: 56,
                height: 5,
                decoration: BoxDecoration(color: kGedempt, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// De foto in het vierkant van een kaart, met de cirkel van het rondje in Nu speelt erover.
class _RondVoorbeeld extends StatelessWidget {
  const _RondVoorbeeld({required this.beeld, required this.plek, required this.schaal, this.rand = false});

  final Uint8List beeld;
  final Rect plek;
  final double schaal;

  /// Groot: het hele vierkant, met de cirkel erop getekend. Klein: alleen de cirkel.
  final bool rand;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final foto = Stack(fit: StackFit.expand, children: [
      ColoredBox(color: kAchtergrond),
      Positioned.fromRect(
        rect: Rect.fromLTWH(plek.left * schaal, plek.top * schaal, plek.width * schaal, plek.height * schaal),
        child: Image.memory(beeld,
            fit: BoxFit.fill,
            cacheWidth: decodeerBreedte(plek.width * schaal * dpr),
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox()),
      ),
    ]);
    if (!rand) return ClipOval(child: foto);
    return Stack(fit: StackFit.expand, children: [
      foto,
      IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white70, width: 1.5)),
        ),
      ),
    ]);
  }
}

/// De kop zoals hij op dat scherm komt: grijs, met dezelfde waas ([kopWaas]), de balk erboven en de naam (of het logo) op zijn
/// plek. Op een tv ([tv]) de hele tekstkolom, met dezelfde widget als de pagina: die staat naast de artiest.
class _Voorbeeld extends StatelessWidget {
  const _Voorbeeld({
    required this.naam,
    required this.beeld,
    required this.plek,
    required this.vak,
    required this.balk,
    required this.smal,
    required this.tv,
    required this.feiten,
    required this.logo,
    required this.schaal,
  });

  final String naam;
  final Uint8List beeld;
  final Rect plek;
  final Size vak;
  final double balk, schaal;
  final bool smal, tv;
  final TvFeiten? feiten;
  final Uint8List? logo;

  /// De naam of het logo, op ware grootte: de hele kolom wordt daarna verkleind.
  Widget _tvNaam(BuildContext context) {
    const schaal = TextScaler.linear(kTvTekstSchaal);
    final ruimte = tvTekstBreed(vak.width);
    final letters = KopNaam(naam: naam, grootte: tvNaamGrootte(naam, ruimte, schaal, DefaultTextStyle.of(context).style), kleur: kTekst);
    return switch (logo) {
      null => letters,
      final l => KopLogo(
          logo: l, kleur: kTekst, hoogte: kopLogoHoogte(vak.width, tv: true), breedte: ruimte, terugval: letters),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = schaal;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final grootte = artiestNaamGrootte(vak.width);
    final naamTekst = Text(naam.toUpperCase(),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: kTekst, fontSize: math.max(9, grootte * s), fontWeight: FontWeight.w800, height: .95));
    final l = logo;
    return Stack(fit: StackFit.expand, children: [
      ColoredBox(color: kAchtergrond),
      Positioned(
        left: plek.left * s,
        top: plek.top * s,
        width: plek.width * s,
        height: plek.height * s,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0, 0, 0, 1, 0, //
          ]),
          child: metZachteRanden(
            Image.memory(beeld,
                fit: BoxFit.fill,
                cacheWidth: decodeerBreedte(plek.width * s * dpr),
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox()),
            plek,
            vak,
            tv: tv,
          ),
        ),
      ),
      ...kopWaas(smal: smal, tv: tv, balk: balk, zacht: smal, schaal: s),
      if (tv)
        Positioned(
          left: kopMarge(vak.width, tv: true) * s,
          top: (balk + kTvTekstBoven) * s,
          child: IgnorePointer(
            child: Transform.scale(
              scale: s,
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(kTvTekstSchaal)),
                child: TvKopTekst(breedte: vak.width, naam: _tvNaam(context), feiten: feiten),
              ),
            ),
          ),
        )
      else
        // De naam of het logo, ongeveer waar hij in de echte kop staat — om te zien wat hij bedekt. Op een breed
        // scherm staan de feiten en de knoppen er nog onder (zo'n 180 punten, en op een iPad 245: daar lopen de
        // feiten over twee regels), op een gsm onder de foto.
        Positioned(
        left: kopMarge(vak.width, tv: false) * s,
        right: smal ? 18 * s : vak.width * s * .45,
        bottom: (smal ? 14 : (vak.width >= 1280 ? 180 : 245)) * s,
        child: IgnorePointer(
          child: l == null
              ? naamTekst
              : Align(
                  alignment: Alignment.bottomLeft,
                  child: KopLogo(
                      logo: l,
                      kleur: kTekst,
                      hoogte: kopLogoHoogte(vak.width, tv: false) * s,
                      breedte: (smal ? vak.width - 36 : 520) * s,
                      terugval: naamTekst),
                ),
        ),
      ),
    ]);
  }
}
