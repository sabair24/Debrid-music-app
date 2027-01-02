/// Kiezen tussen je eigen hoes en een grotere, album na album.
///
/// Saber, 02-01-2027: *"nee laat mij kiezen in een scherm"*. Twee hoezen, zo groot als het scherm toelaat, want het verschil zit in de
/// scherpte en de kleuren. Tik op de hoes die je wil, en de volgende staat er.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../hoes_keuze.dart';
import '../hoes_scherper.dart';
import '../tv.dart';
import 'kleuren.dart';
import 'maten.dart';
import 'typografie.dart';

class HoezenKiezenScherm extends StatefulWidget {
  const HoezenKiezenScherm({super.key, required this.keuzes, required this.eigenHoes, this.alleen, this.beeldVan = NetworkImage.new});

  final HoesKeuzes keuzes;

  /// De hoes die het album nu heeft. Null: nog niet op dit toestel.
  final ImageProvider? Function(HoesKeuze k) eigenHoes;

  /// Alleen dit album ([HoesKeuze.sleutel]), vanaf de albumpagina.
  final String? alleen;

  final ImageProvider Function(String url) beeldVan;

  @override
  State<HoezenKiezenScherm> createState() => _HoezenKiezenSchermState();
}

class _HoezenKiezenSchermState extends State<HoezenKiezenScherm> {
  /// De vragen zoals ze er lagen toen je begon: komt er onderweg een bij, dan verspringt er niets onder je vinger.
  List<HoesKeuze>? _vragen;
  int _i = 0;

  /// Wat je koos, per vraag. Overgeslagen staat er niet in.
  final _koos = <String, bool>{};

  /// Je eigen hoes zoals ze was: na "de grotere" heeft het album die al, en dan stond er bij Vorige twee keer dezelfde.
  final _eigen = <String, ImageProvider>{};
  ImageProvider? _eigenHoes(HoesKeuze k) {
    final al = _eigen[k.sleutel];
    if (al != null) return al;
    final h = widget.eigenHoes(k);
    return h == null ? null : _eigen[k.sleutel] = h;
  }

  /// De hoes waar je net op tikte: even te zien voor de volgende komt.
  bool? _net;
  static const _toon = Duration(milliseconds: 320);

  @override
  void initState() {
    super.initState();
    unawaited(_haal());
  }

  Future<void> _haal() async {
    List<HoesKeuze> lijst() => [for (final k in widget.keuzes.lijst) if (widget.alleen == null || k.sleutel == widget.alleen) k];
    if (lijst().isEmpty) await widget.keuzes.ververs();
    if (!mounted) return;
    setState(() => _vragen = lijst());
    _legKlaar();
  }

  HoesKeuze? get _nu => switch (_vragen) { final v? when _i < v.length => v[_i], _ => null };

  /// Op welke maat de grotere hier opgehaald wordt: scherp op dit scherm, en niet meer data dan nodig.
  double _zijde = 300;
  String _adres(HoesKeuze k) {
    final nodig = _zijde * MediaQuery.devicePixelRatioOf(context);
    final maat = const [600, 1000, 1500].firstWhere((m) => m >= nodig, orElse: () => kHoesTot);
    return appleHoes(k.url, math.min(maat, k.groot));
  }

  /// Op een tv: waar de selectie nu staat, op de grotere (waar) of op je eigen hoes. Haar naam wordt paars, zoals letters daar overal.
  bool? _opTv;

  /// Op een tv: waar de selectie staat als vraag i opkomt, op je eigen hoes; na de laatste op Sluiten. Zonder dit sprong ze na een
  /// keuze naar Vorige, en draaide de volgende OK die keuze terug.
  final _knopen = <int, FocusNode>{};
  FocusNode _knoop(int i) => _knopen.putIfAbsent(i, FocusNode.new);

  @override
  void dispose() {
    for (final k in _knopen.values) {
      k.dispose();
    }
    super.dispose();
  }

  /// De volgende grote hoes alvast ophalen.
  void _legKlaar() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final v = _vragen;
        if (!mounted || v == null || _i + 1 >= v.length) return;
        unawaited(precacheImage(widget.beeldVan(_adres(v[_i + 1])), context, onError: (_, __) {}));
      });

  Future<void> _kies(bool groter) async {
    final k = _nu;
    if (k == null || _net != null) return;
    setState(() => _net = groter);
    final klaar = widget.keuzes.kies(k, groter: groter);
    _koos[k.sleutel] = groter;
    await Future<void>.delayed(_toon);
    if (mounted) _ga(1);
    if (await klaar || !mounted) return;
    setState(() => _koos.remove(k.sleutel));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(groter
            ? '${k.titel}: de grotere hoes kwam niet binnen. De vraag blijft staan.'
            : '${k.titel}: je keuze kwam niet bij de pc. De vraag blijft staan.')));
  }

  void _ga(int stap) {
    setState(() {
      _net = null;
      _i += stap;
    });
    _legKlaar();
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _knoop(_i).requestFocus();
      });
    }
  }

  /// Een stap terug draait je antwoord terug.
  void _vorige() {
    if (_i == 0 || _net != null) return;
    _ga(-1);
    final k = _nu!;
    if (_koos.remove(k.sleutel) != null) unawaited(widget.keuzes.terug(k));
  }

  @override
  Widget build(BuildContext context) {
    final v = _vragen, k = _nu;
    return Scaffold(
      backgroundColor: kAchtergrond,
      appBar: AppBar(
        backgroundColor: kAchtergrond,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: k == null
            ? const Text('Hoezen kiezen')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k.titel, maxLines: 1, overflow: TextOverflow.ellipsis, style: kKopKlein),
                Text(k.artiest, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTekstBij),
              ]),
        actions: [
          if (k != null && v!.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: kRuimte16),
              child: Center(child: Text('${_i + 1} van ${v.length}', key: const ValueKey('hoeskeuze-teller'), style: kTekstBij)),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: v == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Expanded(
                  child: k == null
                      ? _klaar(v)
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: KeyedSubtree(key: ValueKey('hoeskeuze-$_i'), child: _paar(k)),
                        ),
                ),
                if (v.isNotEmpty) _onderaan(k),
              ]),
      ),
    );
  }

  Widget _onderaan(HoesKeuze? k) => Padding(
        padding: const EdgeInsets.fromLTRB(kRuimte16, kRuimte4, kRuimte16, kRuimte12),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton.icon(
            key: const ValueKey('hoeskeuze-vorige'),
            onPressed: _i == 0 ? null : _vorige,
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: const Text('Vorige'),
          ),
          if (k != null)
            Flexible(
                child: Text(isTv ? 'Kies met OK' : 'Tik op de hoes die je wil',
                    textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: kTekstKlein)),
          if (k == null)
            FilledButton(
                key: const ValueKey('hoeskeuze-sluit'),
                focusNode: _knoop(_i),
                autofocus: isTv,
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Sluiten'))
          else
            TextButton(
                key: const ValueKey('hoeskeuze-over'), onPressed: () => _net == null ? _ga(1) : null, child: const Text('Overslaan')),
        ]),
      );

  Widget _klaar(List<HoesKeuze> v) {
    final groter = _koos.values.where((g) => g).length, eigen = _koos.length - groter, over = v.length - _koos.length;
    String zin(int n, String een, String meer) => n == 1 ? een : '$n $meer';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(kRuimte24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(v.isEmpty ? 'Niets om te kiezen' : 'Dat waren ze', style: kKop, textAlign: TextAlign.center),
          const SizedBox(height: kRuimte8),
          Text(
              v.isEmpty
                  ? 'Vindt de app een grotere hoes die op de jouwe lijkt, dan staat ze hier.'
                  : [
                      if (groter > 0) zin(groter, '1 grotere hoes', 'grotere hoezen'),
                      if (eigen > 0) zin(eigen, '1 keer je eigen hoes', 'keer je eigen hoes'),
                      if (over > 0) zin(over, '1 overgeslagen, die blijft klaarliggen', 'overgeslagen, die blijven klaarliggen'),
                    ].join(', '),
              key: const ValueKey('hoeskeuze-uitslag'),
              style: kTekstBij,
              textAlign: TextAlign.center),
        ]),
      ),
    );
  }

  /// Naast elkaar waar het scherm breed is, onder elkaar waar het hoog is: zo worden ze allebei het grootst.
  Widget _paar(HoesKeuze k) => LayoutBuilder(builder: (context, c) {
        final schaal = MediaQuery.textScalerOf(context);
        final regel = (schaal.scale(14) * 1.5).ceilToDouble() + kRuimte8;
        final naast = math.min((c.maxWidth - 3 * kRuimte24) / 2, c.maxHeight - regel - kRuimte12);
        final onder = math.min(c.maxWidth - 2 * kRuimte24, (c.maxHeight - 2 * regel - kRuimte24 - kRuimte12) / 2);
        final zijde = math.max(80.0, math.max(naast, onder));
        _zijde = zijde;
        final beide = [
          _hoes(k, groter: false, zijde: zijde, regel: regel),
          SizedBox(width: naast >= onder ? kRuimte24 : 0, height: naast >= onder ? 0 : kRuimte24),
          _hoes(k, groter: true, zijde: zijde, regel: regel),
        ];
        return Center(
          child: naast >= onder ? Row(mainAxisSize: MainAxisSize.min, children: beide) : Column(mainAxisSize: MainAxisSize.min, children: beide),
        );
      });

  Widget _hoes(HoesKeuze k, {required bool groter, required double zijde, required double regel}) {
    final beeld = groter ? widget.beeldVan(_adres(k)) : _eigenHoes(k);
    final maat = groter ? k.groot : k.maat, naam = groter ? 'Van Apple' : 'Jouw hoes';
    final gekozen = _net == groter;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: _net == null || gekozen ? 1 : .25,
      child: Semantics(
        button: true,
        label: '$naam, $maat bij $maat',
        child: SizedBox(
          width: zijde,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Pressable(
              key: ValueKey(groter ? 'hoeskeuze-groter' : 'hoeskeuze-eigen'),
              focusNode: groter ? null : _knoop(_vragen!.indexOf(k)),
              autofocus: isTv && !groter,
              focusScale: isTv ? 1.05 : 1.02,
              ringOnFocus: !isTv,
              onFocusChange: (op) {
                if (isTv) setState(() => _opTv = op ? groter : (_opTv == groter ? null : _opTv));
              },
              borderRadius: BorderRadius.circular(kHoek12),
              onPressed: () => unawaited(_kies(groter)),
              child: SizedBox.square(
                dimension: zijde,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kHoek12),
                  child: Stack(fit: StackFit.expand, children: [
                    ColoredBox(color: kPaneelHoog),
                    if (beeld != null)
                      Image(
                        image: beeld,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        loadingBuilder: (_, w, p) => p == null ? w : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                        errorBuilder: (_, __, ___) =>
                            Center(child: Text('Deze hoes laadt niet', style: kTekstBij, textAlign: TextAlign.center)),
                      ),
                    if (gekozen)
                      Center(
                        child: DecoratedBox(
                          decoration: const BoxDecoration(color: Color(0xCC07080C), shape: BoxShape.circle),
                          child: Padding(
                              padding: const EdgeInsets.all(kRuimte12),
                              child: Icon(Icons.check_rounded, size: 36, color: Colors.white)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
            SizedBox(
              height: regel,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text(naam, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: _opTv == groter ? kTekstNormaal.copyWith(color: kPaarsOpGlas) : kTekstNormaal)),
                Text('$maat × $maat', style: kTekstBij),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
