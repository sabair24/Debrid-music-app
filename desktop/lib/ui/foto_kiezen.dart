/// "Foto kiezen": de foto van een artiest zoeken, bekijken, vervangen en weghalen, zonder de app te verlaten.
///
/// Saber, 19-12-2026: "ik vindt het geen goed systeem om de afbeelding link te kopieren is omslagtig, het zou beter direct zijn
/// in de app, door een zoek functie in de app en download full resolutie via de app, met altijd de hoge resolutie indicatie
/// eronder." En: "maak het ook mogelijk om artiest foto's te verwijderen".
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../artiestfoto.dart';
import '../artiestfoto_bronnen.dart';
import '../artiestfoto_haler.dart';
import '../artiestwie.dart';
import '../artwork.dart' show decodeWidth;
import '../beeldvorm.dart';
import '../beeldmaat.dart' show imageSize;
import '../eigen_foto.dart';
import '../foto_van_toestel.dart';
import '../fotomaat.dart';
import '../library.dart';
import '../rutracker_login.dart' show rutrackerVensterKan;
import '../settings.dart';
import '../tv.dart';
import '../voorbeeldfoto.dart';
import 'foto_zoeken.dart';
import 'kleuren.dart';
import 'kopbewerker.dart';
import 'tvkop.dart' show TvFeiten;
import 'vlak.dart';

/// Zoekt een foto in een venster in de app, beginnend met [woorden]; null als je niets koos.
typedef FotoZoeker = Future<GevondenFoto?> Function(BuildContext context, String woorden);

/// Een foto uit je fotogalerij of van je schijf; null als je niets koos.
typedef FotoVanToestel = Future<GevondenFoto?> Function();

/// Open "Foto kiezen" voor [artiest]: true als er iets veranderde, false bij "Overslaan", null als je het venster sloot. Op een
/// tv is er niets te kiezen (Saber, 19-12-2026: "shield niet want dat is niet handig").
Future<bool?> kiesArtiestFoto(BuildContext context, String artiest,
    {Uint8List? logo, String? teller, TvFeiten? feiten}) async {
  if (isTv || artiest.trim().isEmpty) return null;
  return showDialog<bool>(
          context: context,
          builder: (_) => FotoKiezen(
                artiest: artiest,
                logo: logo,
                feiten: feiten,
                teller: teller,
                // Zonder ingebouwd webvenster (Linux) is er geen zoekknop; de rest werkt gewoon.
                zoek: rutrackerVensterKan ? zoekFotoOpGoogle : null,
                vanToestel: fotoVanToestel,
                toestelLabel: opTelefoonOfTablet ? 'Uit je foto\'s' : 'Bestand kiezen',
              ));
}

class FotoKiezen extends StatefulWidget {
  const FotoKiezen({
    super.key,
    required this.artiest,
    this.logo,
    this.feiten,
    this.teller,
    this.bronnen,
    this.zoek,
    this.vanToestel,
    this.toestelLabel = 'Bestand kiezen',
  });

  final String artiest;

  /// Het logo van TheAudioDB voor de voorvertoning, als de aanroeper het al heeft.
  final Uint8List? logo;

  /// Wat er op de artiestpagina onder de naam staat, voor het voorbeeld van de tv; null als je van elders komt.
  final TvFeiten? feiten;

  /// "3 van 46", als je de lijst met wazige foto's afwerkt.
  final String? teller;

  /// Alleen voor een toets anders dan de echte.
  final FotoBronnen? bronnen;
  final FotoZoeker? zoek;
  final FotoVanToestel? vanToestel;
  final String toestelLabel;

  @override
  State<FotoKiezen> createState() => _FotoKiezenState();
}

class _FotoKiezenState extends State<FotoKiezen> {
  /// Zoals hij heet. [FotoKiezen.artiest] kan ook een sleutel zijn, als er meer mensen zo heten ([ArtiestWijzer.kaal]).
  String get _naam => ArtiestWijzer.kaal(widget.artiest);

  List<FotoKandidaat> _fotos = const [];
  Map<String, (int, int)> _maten = const {};
  StreamSubscription<List<FotoKandidaat>>? _bron;
  bool _laadt = true, _allesTonen = false, _metLink = false, _boven = false;

  /// Het adres dat nu opgehaald wordt.
  String? _haalt;
  String? _fout;
  final _link = TextEditingController();

  final _rij = VoorbeeldRij();

  /// De echte maat van een foto die al in een tegel staat. Alleen voor het cijfer eronder: de volgorde blijft die van daarvoor,
  /// anders verspringen de tegels onder je hand.
  final _echt = <String, (int, int)>{};

  /// De foto voor een tegel. Is dat meteen de foto zelf, dan meten we hem ook: TheAudioDB, Deezer en Discogs noemen geen maat,
  /// of een ronde.
  Future<Uint8List?> _tegelfoto(String adres) async {
    final b = await _rij.haal(adres);
    final m = b == null ? null : imageSize(b);
    if (m != null && mounted && _echt[adres] != (m.w, m.h)) setState(() => _echt[adres] = (m.w, m.h));
    return b;
  }

  @override
  void initState() {
    super.initState();
    final bronnen = widget.bronnen ?? (a) => appFotos(a, context.read<AppSettings>());
    _bron = bronnen(widget.artiest).listen((l) {
      if (mounted) setState(() => _fotos = l);
    }, onDone: () {
      if (!mounted) return;
      setState(() => _laadt = false);
      unawaited(_meetOnbekende());
    });
    unawaited(context.read<LibraryStore>().fotoMaten().then((m) {
      if (mounted) setState(() => _maten = m);
    }));
  }

  @override
  void dispose() {
    unawaited(_bron?.cancel());
    _rij.sluit();
    _link.dispose();
    super.dispose();
  }

  /// Een bron die geen maat geeft: zelf meten in plaats van "maat onbekend". Hoogstens zes, want dat is telkens een foto halen.
  Future<void> _meetOnbekende() async {
    for (final f in _fotos.where((f) => !f.maatBekend).take(6).toList()) {
      final b = await _rij.haal(f.adres);
      final m = b == null ? null : imageSize(b);
      if (!mounted) return;
      if (m == null) continue;
      setState(() => _fotos = [for (final x in _fotos) x.adres == f.adres ? x.metMaat(m.w, m.h) : x]);
    }
  }

  (int, int)? _maatVan(String adres) {
    if (_maten[fotoHash(adres)] ?? _echt[adres] case final m?) return m;
    for (final f in _fotos) {
      if (f.adres == adres && f.maatBekend) return (f.breedte, f.hoogte);
    }
    return null;
  }

  /// Bekijk de foto op [adres] op elk scherm, en bewaar hem als je dat wilt.
  Future<void> _bekijk(String adres, {Uint8List? bytes, Fotoplek plek = Fotoplek.alle, bool bijstellen = false}) async {
    if (_haalt != null) return;
    final lib = context.read<LibraryStore>();
    setState(() {
      _haalt = adres;
      _fout = null;
    });
    final b = bytes ?? await artiestFotoHaler.origineel(adres);
    if (!mounted) return;
    setState(() => _haalt = null);
    final m = b == null ? null : imageSize(b);
    if (b == null || m == null) {
      setState(() => _fout = 'Deze foto is niet op te halen. Kies een andere.');
      return;
    }
    final vorige = {for (final s in KopScherm.values) s: lib.kopVoor(widget.artiest, s)};
    final klaar = await showDialog<bool>(
      context: context,
      builder: (c) => KopBewerker.foto(
        naam: _naam,
        beeld: b,
        logo: widget.logo,
        feiten: widget.feiten,
        bronMaat: Size(m.w.toDouble(), m.h.toDouble()),
        plek: plek,
        begin: isCompact(c)
            ? KopScherm.gsm
            : beeldvormVan(scherm: MediaQuery.sizeOf(c), tv: false) == Beeldvorm.staand
                ? KopScherm.staand
                : KopScherm.pc,
        vorige: bijstellen ? const {} : vorige,
        huidig: bijstellen ? vorige : const {},
        huidigRond: bijstellen ? KopInstelling.lees(lib.chosenArtistArt(widget.artiest, kSoortKopRond)) : null,
        bewaarFoto: (plek, koppen) => bewaarArtiestFoto(lib, widget.artiest, adres, b,
            plek: plek, koppen: koppen, kop: kopFotoLang(tv: isTv)),
      ),
    );
    if (klaar == true && mounted) _sluit('Foto bewaard. Hij staat meteen op al je toestellen.');
  }

  void _sluit(String melding) {
    final melder = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop(true);
    melder?.showSnackBar(SnackBar(content: Text(melding)));
  }

  Future<void> _zet(Map<String, String> vak, String melding) async {
    setState(() => _fout = null);
    try {
      await context.read<LibraryStore>().zetArtiestVak(widget.artiest, vak);
    } catch (e) {
      if (mounted) setState(() => _fout = 'Niet bewaard: $e');
      return;
    }
    if (mounted) _sluit(melding);
  }

  /// Saber wil het elke keer gevraagd worden (19-12-2026): een andere foto, of helemaal geen.
  Future<void> _verwijder(String adres) async {
    final vak = context.read<LibraryStore>().artiestVak(widget.artiest);
    final weg = {adres, ...nooitMeer(vak)};
    final rest = gekozenFotos(vak).difference({adres});
    final volgende = rest.isNotEmpty
        ? rest.first
        : scherpsteEerst(_fotos.where((f) => !weg.contains(f.adres))).firstOrNull?.adres;
    final keus = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPaneel,
        title: const Text('Foto verwijderen'),
        content: Text(volgende != null
            ? 'De app toont deze foto van $_naam niet meer. Wat komt er in de plaats?'
            : 'De app toont deze foto van $_naam niet meer. Een andere vond ze niet: zoek er zelf een, of kies '
                'geen foto.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Annuleren')),
          TextButton(
              key: const ValueKey('verwijder-geen'),
              onPressed: () => Navigator.of(c).pop('geen'),
              child: const Text('Geen foto')),
          if (volgende != null)
            FilledButton(
                key: const ValueKey('verwijder-andere'),
                onPressed: () => Navigator.of(c).pop('andere'),
                child: const Text('Andere foto')),
        ],
      ),
    );
    if (keus == null || !mounted) return;
    await _zet(zonderFoto(vak, weg: {adres}, volgende: keus == 'andere' ? volgende : null),
        'Verwijderd. Bij "Eerder gekozen" kan je hem terughalen.');
  }

  Future<void> _google() async {
    final lib = context.read<LibraryStore>();
    final liedje = bekendsteLiedje(_naam, [
      for (final a in lib.albums)
        for (final t in a.tracks) (artiest: t.artist, titel: t.title),
    ]);
    final f = await widget.zoek!(context, zoekwoorden(_naam, liedje: liedje));
    if (f != null && mounted) await _bekijk(f.adres, bytes: f.bytes);
  }

  /// Een eigen foto: uit je fotogalerij, van je schijf, of hierheen gesleept.
  Future<void> _eigen(Future<GevondenFoto?> Function() haal) async {
    if (_haalt != null) return;
    setState(() {
      _haalt = '';
      _fout = null;
    });
    GevondenFoto? f;
    String? fout;
    try {
      f = await haal();
    } on FotoFout catch (e) {
      fout = e.uitleg;
    } catch (e) {
      fout = 'Die foto kon de app niet openen: $e';
    }
    if (!mounted) return;
    setState(() {
      _haalt = null;
      _fout = fout;
    });
    if (f != null) await _bekijk(f.adres, bytes: f.bytes);
  }

  Future<void> _losgelaten(DropDoneDetails d) async {
    setState(() => _boven = false);
    // Staat de voorvertoning of een vraag hierboven open, dan is het niet voor dit venster.
    if (d.files.isEmpty || ModalRoute.of(context)?.isCurrent != true) return;
    await _eigen(() async => maakEigenFoto(await d.files.first.readAsBytes()));
  }

  Future<void> _plak() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (t == null || t.isEmpty || !mounted) return;
    _link.text = t;
    await _metAdres();
  }

  Future<void> _metAdres() async {
    final adres = echtAfbeeldingsadres(_link.text);
    if (adres == null) {
      setState(() => _fout = waaromGeenAdres(_link.text));
      return;
    }
    await _bekijk(adres);
  }

  // ── Tekenen ──────────────────────────────────────────────────────────────────────────────────────────────────────

  Widget _maat((int, int)? m, {double grootte = 11.5, TextAlign? lijn}) {
    final o = m == null ? null : fotoOordeel(m.$1, m.$2);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: m == null ? 'Maat wordt gemeten' : '${m.$1} × ${m.$2}'),
        if (o != null)
          TextSpan(
              text: '\n${o.woord}', style: TextStyle(color: oordeelKleur(o), fontWeight: FontWeight.w600)),
      ]),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: lijn,
      style: TextStyle(fontSize: grootte, height: 1.25, color: kGedempt),
    );
  }

  Widget _kopje(String tekst, {Widget? naast}) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Row(children: [
            Expanded(child: Text(tekst, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
            if (naast != null) naast,
          ]),
        ),
      );

  Widget _raster(BuildContext context, List<FotoKandidaat> fotos, {required bool vanPc}) => SliverGrid(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 190,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            mainAxisExtent: 150 + MediaQuery.textScalerOf(context).scale(48)),
        delegate: SliverChildBuilderDelegate((_, i) => _tegel(fotos[i], vanPc: vanPc), childCount: fotos.length),
      );

  Widget _tegel(FotoKandidaat f, {required bool vanPc}) => Pressable(
        key: ValueKey('foto-${f.adres}'),
        onPressed: () => _bekijk(f.adres),
        borderRadius: BorderRadius.circular(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 144,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: kPaneelHoog),
                _Beeld(key: ValueKey(f.adres), adres: vanPc ? f.adres : f.voorbeeld, haal: vanPc ? _vanPc : _tegelfoto),
                if (_haalt == f.adres)
                  const ColoredBox(
                      color: Colors.black54,
                      child: Center(
                          child: SizedBox(
                              width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)))),
              ]),
            ),
          ),
          const SizedBox(height: 5),
          _maat(_echt[f.adres] ?? (f.maatBekend ? (f.breedte, f.hoogte) : _maatVan(f.adres))),
          Text(fotoBron(f.adres),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.25, color: kGedempt)),
        ]),
      );

  /// De foto('s) van nu, met wat je ermee kan.
  List<Widget> _nu(Map<String, String> vak) {
    final gekozen = gekozenFotos(vak);
    if (gekozen.isEmpty) {
      if (heeftGeenFoto(vak)) {
        return [
          _nuRegel(null, 'Geen foto', 'Je koos ervoor om geen foto te tonen.'),
        ];
      }
      final app = keuzeVanDeApp(_fotos, nooitMeer(vak));
      if (app == null) {
        return [_nuRegel(null, _laadt ? 'Foto zoeken' : 'Nog geen foto', _laadt ? 'Even geduld.' : 'De app vond er geen.')];
      }
      return [_nuRegel(app.adres, 'Nu', 'De app koos deze foto zelf.', vanPc: false)];
    }
    final breed = vak[kSoortLiggend], staand = vak[kSoortStaand] ?? breed, rond = rondAdres(vak);
    return [
      for (final u in gekozen)
        _nuRegel(
            u,
            gekozen.length == 1
                ? 'Nu'
                : [
                    if (u == breed) 'Pc · Mac · tv',
                    if (u == staand) 'Gsm · iPad rechtop',
                    if (u == rond) 'Rondje',
                  ].join(' · '),
            'Door jou gekozen.',
            plek: gekozen.length == 1
                ? Fotoplek.alle
                : u == breed
                    ? Fotoplek.breed
                    : u == staand
                        ? Fotoplek.staand
                        : Fotoplek.rond),
    ];
  }

  Widget _nuRegel(String? adres, String kop, String uitleg, {Fotoplek plek = Fotoplek.alle, bool vanPc = true}) {
    final groot = isCompact(context) ? 112.0 : 150.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: groot,
            height: groot,
            color: kPaneelHoog,
            child: adres == null
                ? Icon(Icons.person_off_outlined, color: kGedempt, size: 34)
                : _Beeld(key: ValueKey(adres), adres: adres, haal: vanPc ? _vanPc : _tegelfoto, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kop, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            if (adres != null) _maat(_maatVan(adres), grootte: 12.5),
            Text(uitleg, style: TextStyle(fontSize: 12, color: kGedempt)),
            if (adres != null) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                GlasKnop(
                  key: ValueKey('nu-bijstellen-${plek.name}'),
                  icoon: Icons.crop_rounded,
                  label: 'Bijstellen',
                  onPressed: _haalt != null ? null : () => _bekijk(adres, plek: plek, bijstellen: true),
                ),
                GlasKnop(
                  key: ValueKey('nu-verwijder-${plek.name}'),
                  icoon: Icons.delete_outline_rounded,
                  label: 'Verwijder',
                  onPressed: _haalt != null ? null : () => _verwijder(adres),
                ),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vak = context.watch<LibraryStore>().artiestVak(widget.artiest);
    final gekozen = gekozenFotos(vak);
    final weg = nooitMeer(vak);
    final eerder = [
      for (final u in eerdereFotos(vak)) FotoKandidaat(u, _maatVan(u)?.$1 ?? 0, _maatVan(u)?.$2 ?? 0),
    ];
    final nuApp = gekozen.isEmpty && !heeftGeenFoto(vak) ? keuzeVanDeApp(_fotos, weg)?.adres : null;
    final verborgen = {...gekozen, ...weg, for (final f in eerder) f.adres, if (nuApp != null) nuApp};
    final alle = scherpsteEerst(_fotos.where((f) => !verborgen.contains(f.adres)));
    final goed = [for (final f in alle) if (f.oordeel != FotoOordeel.teKlein) f];
    final klein = alle.length - goed.length;
    final toon = _allesTonen ? alle : goed;
    final smal = isCompact(context);

    return Dialog(
      backgroundColor: kPaneel,
      insetPadding: EdgeInsets.all(smal ? 8 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: _metSlepen(SizedBox(
        width: dialogWidth(context, 900),
        height: dialogHeight(context, 860),
        child: Padding(
          padding: EdgeInsets.fromLTRB(smal ? 14 : 22, 12, smal ? 14 : 22, 0),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.teller == null ? 'Foto kiezen' : 'Foto kiezen · ${widget.teller}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Text(_naam,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kGedempt, fontSize: 13)),
                ]),
              ),
              if (widget.teller != null)
                TextButton(
                    key: const ValueKey('foto-overslaan'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Overslaan')),
              IconButton(
                  key: const ValueKey('foto-sluiten'),
                  tooltip: 'Sluiten',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop()),
            ]),
            if (_fout != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_fout!,
                      key: const ValueKey('foto-fout'),
                      style: TextStyle(color: oordeelKleur(FotoOordeel.teKlein), fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
            SizedBox(
              height: 10,
              child: _haalt == null
                  ? null
                  : const Align(alignment: Alignment.center, child: LinearProgressIndicator(minHeight: 2)),
            ),
            Expanded(
              child: CustomScrollView(slivers: [
                SliverList.list(children: [
                  ..._nu(vak),
                  if (widget.zoek != null)
                    FilledButton.icon(
                      key: const ValueKey('foto-google'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      icon: const Icon(Icons.travel_explore_rounded),
                      label: const Text('Zoek op Google', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      onPressed: _haalt != null ? null : _google,
                    ),
                ]),
                _kopje(_laadt ? 'Gevonden door de app · zoekt nog' : 'Gevonden door de app'),
                if (toon.isEmpty && !_laadt)
                  SliverToBoxAdapter(
                    child: Text(klein > 0 ? 'Alleen kleine foto\'s, en die worden wazig.' : 'Niets anders gevonden.',
                        style: TextStyle(color: kGedempt, fontSize: 13)),
                  ),
                _raster(context, toon, vanPc: false),
                if (klein > 0)
                  SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const ValueKey('foto-alles'),
                        onPressed: () => setState(() => _allesTonen = !_allesTonen),
                        child: Text(_allesTonen ? 'Kleine foto\'s verbergen' : 'Alles tonen ($klein te klein)'),
                      ),
                    ),
                  ),
                if (eerder.isNotEmpty) ...[
                  _kopje('Eerder gekozen'),
                  _raster(context, eerder, vanPc: true),
                ],
                _kopje('Iets anders'),
                SliverList.list(children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (widget.vanToestel != null)
                      GlasKnop(
                        key: const ValueKey('foto-toestel'),
                        icoon: Icons.photo_library_outlined,
                        label: widget.toestelLabel,
                        onPressed: _haalt != null ? null : () => _eigen(widget.vanToestel!),
                      ),
                    GlasKnop(
                      key: const ValueKey('foto-link'),
                      icoon: Icons.link_rounded,
                      label: 'Link plakken',
                      onPressed: () => setState(() => _metLink = !_metLink),
                    ),
                    if (gekozen.isNotEmpty || heeftGeenFoto(vak))
                      GlasKnop(
                        key: const ValueKey('foto-app-kiest'),
                        icoon: Icons.auto_fix_high_rounded,
                        label: 'Laat de app kiezen',
                        onPressed: _haalt != null ? null : () => _zet(appKiest(vak), 'De app kiest de foto weer zelf.'),
                      ),
                  ]),
                  if (_metLink) ...[
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('foto-adres'),
                      controller: _link,
                      autofocus: true,
                      enabled: _haalt == null,
                      onSubmitted: (_) => _metAdres(),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: kInkt.withValues(alpha: .06),
                        hintText: 'Het adres van een foto',
                        hintStyle: TextStyle(color: kGedempt, fontSize: 13),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        suffixIcon: IconButton(
                            tooltip: 'Plakken en bekijken',
                            icon: const Icon(Icons.content_paste_rounded, size: 20),
                            onPressed: _plak),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                ]),
              ]),
            ),
          ]),
        ),
      )),
    );
  }

  /// Op de pc en de Mac sleep je een foto zo op het venster.
  Widget _metSlepen(Widget kind) => opTelefoonOfTablet
      ? kind
      : DropTarget(
          onDragEntered: (_) => setState(() => _boven = true),
          onDragExited: (_) => setState(() => _boven = false),
          onDragDone: (d) => unawaited(_losgelaten(d)),
          child: Stack(children: [
            kind,
            if (_boven)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: kPaneel.withValues(alpha: .9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: kAccent, width: 2)),
                    child: const Text('Laat los om deze foto te bekijken',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
          ]),
        );
}

/// Een gekozen foto, zoals elk scherm hem krijgt: van de pc. Zo zie je hem ook als de site weg is.
Future<Uint8List?> _vanPc(String adres) => artiestFotoHaler.haal(adres, lang: kPortretLang);

/// Een foto in het venster: [haal] geeft hem, van de pc of van de site (een kandidaat staat nog niet op de pc). Lukt het niet,
/// dan staat er een knop om het nog eens te vragen in plaats van een leeg vak.
class _Beeld extends StatefulWidget {
  const _Beeld({super.key, required this.adres, required this.haal, this.fit = BoxFit.contain});

  final String adres;
  final Future<Uint8List?> Function(String adres) haal;
  final BoxFit fit;

  @override
  State<_Beeld> createState() => _BeeldState();
}

class _BeeldState extends State<_Beeld> {
  late Future<Uint8List?> _beeld = widget.haal(widget.adres);

  @override
  void didUpdateWidget(_Beeld oud) {
    super.didUpdateWidget(oud);
    if (oud.adres != widget.adres) _beeld = widget.haal(widget.adres);
  }

  Widget _nietGelukt() => Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('opnieuw-${widget.adres}'),
          onTap: () => setState(() {
            _beeld = widget.haal(widget.adres);
          }),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.refresh_rounded, color: kGedempt, size: 24),
              const SizedBox(height: 4),
              Text('Opnieuw', style: TextStyle(color: kGedempt, fontSize: 12)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _beeld,
        builder: (_, s) {
          // Eerst kijken of het klaar is: na "Opnieuw" houdt een FutureBuilder het oude antwoord nog vast.
          if (s.connectionState != ConnectionState.done) {
            // Stil en geen wieltje: dat tekent zestig keer per seconde, en dan komt de foto zelf trager binnen.
            return Icon(Icons.image_outlined, color: kGedempt.withValues(alpha: .35), size: 24);
          }
          final b = s.data;
          if (b == null) return _nietGelukt();
          return Image.memory(b,
              fit: widget.fit,
              alignment: const Alignment(0, -.4),
              cacheWidth: decodeWidth(190),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, color: kGedempt, size: 24));
        },
      );
}
