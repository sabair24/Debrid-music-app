/// Het boekje van een album, over het hele scherm.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../artwork.dart' show kleurBuitenDeTekendraad;
import '../tv.dart';
import '../ui/kantel_hoes.dart' show toestelZwaartekracht;
import 'bladerboek.dart';
import 'boekje.dart';
import 'dienst.dart';
import 'ritsel.dart';

/// De achtergrond is hier altijd donker, ook in het lichte thema: de klok en de batterij van het toestel dus licht.
const _opDonker = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarIconBrightness: Brightness.light,
);

class BoekjeScherm extends StatefulWidget {
  const BoekjeScherm({
    super.key,
    required this.vraag,
    required this.albumId,
    required this.dienst,
    this.hoes,
    this.ritsel,
    this.zwaartekracht,
  });

  final BoekjeVraag vraag;
  final String albumId;
  final BoekjeDienst dienst;

  /// De hoes die er al is: die staat er meteen.
  final Uint8List? hoes;
  final Ritsel? ritsel;

  /// Hoe het toestel gehouden wordt. Null: van het toestel zelf, op een gsm of tablet.
  final Stream<Offset>? zwaartekracht;

  /// Zonder schuiven vanaf de rand: op een iPad is dat de beweging waarmee je terugbladert.
  static Route<void> route(BoekjeScherm scherm) => PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 240),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (_, _, _) => scherm,
    transitionsBuilder: (_, in_, _, kind) => FadeTransition(opacity: in_, child: kind),
  );

  @override
  State<BoekjeScherm> createState() => BoekjeSchermState();
}

@visibleForTesting
class BoekjeSchermState extends State<BoekjeScherm> with SingleTickerProviderStateMixin {
  /// Van elke bladzijde een kleine versie, zodat snel bladeren nooit een lege bladzijde toont.
  static const _kleinHoog = 240;

  /// Hoogstens zo scherp als het boek op je scherm groot is: een Mac toont een bladzijde op 2000 punten. De Shield tekent op 1080.
  static final _vol = isTv ? 1400 : 2200;

  /// En ingezoomd: een digitaal boekje heeft meer te geven dan een scan.
  static const _ingezoomd = kBesteHoogte;

  final regelaar = BladerRegelaar();
  final kijker = TransformationController();
  final _kantel = ValueNotifier(0.0);
  final _focus = FocusNode(debugLabel: 'boekje');
  late final _zoomt = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _zoomPad;
  StreamSubscription<Offset>? _zwaarte;
  double? _rust;

  late final ValueNotifier<BoekjeStand> _stand = widget.dienst.stand(widget.vraag);
  List<ui.Image?> _groot = [], _klein = [], _beelden = [null, null];

  /// Op welke hoogte een grote is ingelezen, of dat van de beste scan was, en of het de scherpere was.
  List<({int hoog, bool scherp, bool helder})> _hoe = [];
  final _bezig = <int>{};
  final _mislukt = <int>{};
  ui.Image? _hoes;

  /// [_hoes] op een bladzijde van [_hoesBreed], als die een andere vorm heeft.
  ui.Image? _hoesBlad;
  double _hoesBreed = 0;
  int _versie = 0, _boekVersie = -1;
  double _pixels = 1080;
  Color _kleur = const Color(0xff2a2522);
  bool _groter = false;

  Boekje? get _boekje => _stand.value.boekje;

  @override
  void initState() {
    super.initState();
    _stand.addListener(_nieuweStand);
    kijker.addListener(_kijkt);
    _zoomt.addListener(() => kijker.value = _zoomPad!.value);
    unawaited(_zetHoes());
    unawaited(widget.ritsel?.klaar());
    unawaited(widget.dienst.zorg(widget.vraag, widget.albumId, openen: true));
    if (widget.zwaartekracht != null || (!isTv && (Platform.isAndroid || Platform.isIOS))) {
      _zwaarte = (widget.zwaartekracht ?? toestelZwaartekracht()).listen(
        _kanteling,
        onError: (_) {},
        cancelOnError: true,
      );
    }
    _nieuweStand();
  }

  @override
  void dispose() {
    unawaited(_zwaarte?.cancel());
    _stand.removeListener(_nieuweStand);
    for (final b in [..._groot, ..._klein, _hoes, _hoesBlad]) {
      b?.dispose();
    }
    _zoomt.dispose();
    kijker.dispose();
    regelaar.dispose();
    _kantel.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Hoe je het toestel vasthoudt telt niet, alleen dat je het beweegt: dan glijdt het licht over het papier.
  void _kanteling(Offset g) {
    if (!mounted) return;
    final x = MediaQuery.orientationOf(context) == Orientation.portrait ? g.dx : g.dy;
    final rust = _rust = (_rust ?? x) + (x - (_rust ?? x)) * .02;
    final nieuw = ((x - rust) * 2.6).clamp(-1.0, 1.0);
    if ((nieuw - _kantel.value).abs() > .04) _kantel.value = nieuw;
  }

  // ── Laden ────────────────────────────────────────────────────────

  Future<ui.Image?> _lees(Uint8List b, int hoog) async {
    try {
      final c = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(b),
        getTargetSize: (w, h) => ui.TargetImageSize(height: math.min(h, hoog)),
      );
      final i = (await c.getNextFrame()).image;
      c.dispose();
      return i;
    } catch (_) {
      return null;
    }
  }

  Future<void> _zetHoes() async {
    final b = widget.hoes ?? widget.vraag.hoes;
    if (b == null) return;
    final i = await _lees(b, 1080);
    if (!mounted) return i?.dispose();
    setState(() {
      _hoes = i;
      _stel();
    });
    try {
      final k = await kleurBuitenDeTekendraad(b);
      if (k != null && mounted) setState(() => _kleur = Color(k));
    } catch (_) {
      // Zonder kleur blijft de achtergrond neutraal.
    }
  }

  void _nieuweStand() {
    if (!mounted) return;
    final b = _boekje;
    setState(() {
      if (b != null && b.versie != _boekVersie) {
        _boekVersie = b.versie;
        _weg([..._groot, ..._klein]);
        _groot = List.filled(b.bladen.length, null);
        _klein = List.filled(b.bladen.length, null);
        _hoe = List.filled(b.bladen.length, (hoog: 0, scherp: false, helder: false));
        _mislukt.clear();
      }
      _stel();
    });
    _laad();
  }

  /// Een beeld dat nog op het scherm staat, mag pas na dit beeld weg.
  void _weg(Iterable<ui.Image?> oud) {
    final l = [for (final b in oud) ?b];
    if (l.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final b in l) {
        b.dispose();
      }
    });
  }

  /// De hoes voor op de voorkant. Een digitaal boekje is breder dan een hoes: dan in het midden, want uitgerekt is het een ander
  /// gezicht.
  ui.Image? _opMaat(double breed) {
    final h = _hoes;
    if (h == null || (breed / (h.width / h.height) - 1).abs() < .12) return h;
    if (_hoesBlad != null && _hoesBreed == breed) return _hoesBlad;
    _weg([_hoesBlad]);
    _hoesBreed = breed;
    final maat = Size((h.height * breed).roundToDouble(), h.height.toDouble());
    final vak = applyBoxFit(BoxFit.contain, Size(h.width.toDouble(), h.height.toDouble()), maat).destination;
    final opname = ui.PictureRecorder();
    Canvas(opname)
      ..drawColor(const Color(0xFF101010), BlendMode.src)
      ..drawImageRect(h, Offset.zero & Size(h.width.toDouble(), h.height.toDouble()),
          Alignment.center.inscribe(vak, Offset.zero & maat), Paint()..filterQuality = FilterQuality.medium);
    final plaat = opname.endRecording();
    _hoesBlad = plaat.toImageSync(maat.width.toInt(), maat.height.toInt());
    plaat.dispose();
    return _hoesBlad;
  }

  void _stel() {
    final hoes = _opMaat(_boekje?.breed ?? 1);
    _beelden = _groot.isEmpty ? [hoes, null] : [for (var i = 0; i < _groot.length; i++) _groot[i] ?? _klein[i]];
    if (_groot.isNotEmpty) _beelden[0] ??= hoes;
    _versie++;
  }

  /// Hoeveel keer omslaan bladzijde [nr] hier vandaan is.
  int _ver(int nr) => ((nr + 1) ~/ 2 - regelaar.opening).abs();

  /// Wat er nu als eerste nodig is: de open bladzijden, dan die ernaast, dan van de rest een kleine.
  ({int nr, bool groot})? _volgende() {
    final b = _boekje;
    if (b == null || !b.bestaat) return null;
    final zuinig = widget.dienst.pc != null && widget.dienst.zuinig(), hoog = _groter ? _ingezoomd : _pixels.ceil();
    final volgorde = [for (var i = 0; i < b.bladen.length; i++) i]..sort((x, y) => _ver(x).compareTo(_ver(y)));
    for (final i in volgorde) {
      if (b.bladen[i] == null || !b.er.contains(i) || _bezig.contains(i) || _mislukt.contains(i)) continue;
      if (_ver(i) > 1) {
        if (zuinig || _klein[i] != null) continue;
        return (nr: i, groot: false);
      }
      final h = _hoe[i], wil = _ver(i) == 0 ? hoog : _pixels.ceil();
      if (_groot[i] == null ||
          h.hoog < wil ||
          (!h.scherp && b.scherp.contains(i)) ||
          h.helder != widget.dienst.helder(b, i)) {
        return (nr: i, groot: true);
      }
    }
    return null;
  }

  void _laad() {
    while (mounted && _bezig.length < 3) {
      final w = _volgende();
      if (w == null) break;
      _bezig.add(w.nr);
      unawaited(_haal(w.nr, w.groot, _boekVersie));
    }
  }

  Future<void> _haal(int nr, bool groot, int versie) async {
    final scherp = _boekje!.scherp.contains(nr), helder = widget.dienst.helder(_boekje!, nr),
        dichtbij = groot && _groter && _ver(nr) == 0,
        hoog = dichtbij ? _ingezoomd : groot ? _pixels.ceil() : _kleinHoog;
    // Wie inzoomt wil het lezen: dan ook op mobiele data de hele bladzijde, maar alleen die openligt.
    final bytes = await widget.dienst.blad(widget.vraag, widget.albumId, nr, klein: dichtbij ? false : null);
    final beeld = bytes == null ? null : await _lees(bytes, hoog);
    _bezig.remove(nr);
    if (!mounted || versie != _boekVersie) return beeld?.dispose();
    if (beeld == null) {
      _mislukt.add(nr);
    } else {
      setState(() {
        if (groot) {
          _weg([_groot[nr]]);
          _groot[nr] = beeld;
          _hoe[nr] = (hoog: hoog, scherp: scherp, helder: helder);
        } else {
          _weg([_klein[nr]]);
          _klein[nr] = beeld;
        }
        _stel();
      });
    }
    _laad();
  }

  void _anderePlek(int _) {
    _mislukt.clear();
    // Met setState: het boek moet de nieuwe lijst hebben vóór de oude beelden weg zijn, anders tekent het een beeld dat er
    // niet meer is.
    setState(() {
      // Grote bladzijden kosten elk een paar MB: alleen die in de buurt blijven.
      for (var i = 0; i < _groot.length; i++) {
        if (_ver(i) <= (isTv || _pixels > 1400 ? 2 : 3) || _klein[i] == null || _groot[i] == null) continue;
        _weg([_groot[i]]);
        _groot[i] = null;
        _hoe[i] = (hoog: 0, scherp: false, helder: false);
      }
      _stel();
    });
    _laad();
  }

  // ── Inzoomen ─────────────────────────────────────────────────────

  void _kijkt() {
    final g = kijker.value.getMaxScaleOnAxis() > 1.02;
    if (g == _groter) return;
    setState(() => _groter = g);
    if (g) _laad();
  }

  /// Twee keer zo groot rond [punt], of terug naar het hele boekje.
  void zoom([Offset? punt]) {
    final maat = _focus.context?.size;
    if (maat == null || _boekje?.bestaat != true) return;
    final p = punt ?? Offset(maat.width * (regelaar.opening == 0 ? .5 : .3), maat.height * .3);
    final doel = _groter
        ? Matrix4.identity()
        : _binnen(Matrix4.translationValues(-p.dx * 1.2, -p.dy * 1.2, 0)..scaleByDouble(2.2, 2.2, 1, 1), maat);
    _zoomPad = Matrix4Tween(
      begin: kijker.value,
      end: doel,
    ).animate(CurvedAnimation(parent: _zoomt, curve: Curves.easeOutCubic));
    unawaited(_zoomt.forward(from: 0));
  }

  Matrix4 _binnen(Matrix4 m, Size maat) {
    final s = m.getMaxScaleOnAxis(), t = m.getTranslation();
    return Matrix4.translationValues(t.x.clamp(-maat.width * (s - 1), 0), t.y.clamp(-maat.height * (s - 1), 0), 0)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _schuif(Offset d) {
    final m = kijker.value.clone()
      ..setTranslationRaw(kijker.value.getTranslation().x + d.dx, kijker.value.getTranslation().y + d.dy, 0);
    kijker.value = _binnen(m, _focus.context!.size!);
  }

  KeyEventResult _toets(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    const stap = 90.0;
    if (_groter) {
      final d = switch (k) {
        LogicalKeyboardKey.arrowRight => const Offset(-stap, 0),
        LogicalKeyboardKey.arrowLeft => const Offset(stap, 0),
        LogicalKeyboardKey.arrowDown => const Offset(0, -stap),
        LogicalKeyboardKey.arrowUp => const Offset(0, stap),
        _ => null,
      };
      if (d != null) {
        _schuif(d);
        return KeyEventResult.handled;
      }
    }
    switch (k) {
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.pageDown || LogicalKeyboardKey.space:
        regelaar.volgende();
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.pageUp:
        regelaar.vorige();
      case LogicalKeyboardKey.home:
        regelaar.naar(0);
      case LogicalKeyboardKey.end:
        regelaar.naar(_groot.length ~/ 2);
      case LogicalKeyboardKey.select || LogicalKeyboardKey.gameButtonA || LogicalKeyboardKey.enter:
        if (e is KeyDownEvent) zoom();
      // Omhoog en omlaag doen niets, maar mogen de markering ook niet meenemen.
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        break;
      case LogicalKeyboardKey.escape:
        _groter ? zoom() : Navigator.of(context).maybePop();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ── Tekenen ──────────────────────────────────────────────────────

  String _waar(bool een) {
    final n = _groot.length, o = regelaar.opening;
    if (n == 0) return '';
    if (o == 0) return 'Voorkant';
    if (o == n ~/ 2) return 'Achterkant';
    return een ? 'Bladzijde ${regelaar.bladzijde} van $n' : 'Bladzijde ${2 * o} en ${2 * o + 1} van $n';
  }

  @override
  Widget build(BuildContext context) {
    final s = _stand.value, b = s.boekje, maat = MediaQuery.sizeOf(context);
    final kleur = HSLColor.fromColor(_kleur);
    Color toon(double licht) => kleur.withLightness(licht).withSaturation(math.min(kleur.saturation, .42)).toColor();
    final een = maat.width < 560 && maat.height > maat.width;
    final onderweg = b == null
        ? 0
        : [
            for (var i = 0; i < b.bladen.length; i++)
              if (b.bladen[i] != null && !b.er.contains(i)) i,
          ].length;
    final melding = b != null && !b.bestaat && !s.bezig
        ? 'Van dit album is geen boekje gevonden.'
        : b == null && s.storing
        ? 'Het archief met boekjes antwoordt niet.'
        : null;

    return PopScope(
      canPop: !_groter,
      onPopInvokedWithResult: (weg, _) {
        if (!weg) zoom();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: _opDonker,
        child: Material(
          color: toon(.07),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-.25, -.45),
                radius: 1.15,
                colors: [toon(.27), toon(.07)],
              ),
            ),
            child: SafeArea(
              minimum: isTv ? tvOverscan : EdgeInsets.zero,
              child: Column(
                children: [
                  _balk(s, een, onderweg),
                  Expanded(
                    child: Focus(
                      focusNode: _focus,
                      autofocus: true,
                      onKeyEvent: _toets,
                      child: LayoutBuilder(
                        builder: (context, ruimte) {
                          final p = ruimte.maxHeight * MediaQuery.devicePixelRatioOf(context);
                          if ((p - _pixels).abs() > 40) {
                            _pixels = p.clamp(400, _vol.toDouble());
                            scheduleMicrotask(_laad);
                          }
                          return Stack(
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  onLongPressStart: isTv ? null : (d) => zoom(d.localPosition),
                                  child: InteractiveViewer(
                                    transformationController: kijker,
                                    minScale: 1,
                                    maxScale: 5,
                                    panEnabled: _groter,
                                    // Een opstaand blad steekt boven zijn vak uit, over de titel. Ingezoomd blijft het erbinnen.
                                    clipBehavior: _groter ? Clip.hardEdge : Clip.none,
                                    child: IgnorePointer(
                                      ignoring: _groter || b == null,
                                      child: Bladerboek(
                                        beelden: _beelden,
                                        versie: _versie,
                                        breed: b?.breed ?? 1,
                                        regelaar: regelaar,
                                        eenBladzijde: een,
                                        kanteling: _kantel,
                                        licht: isTv,
                                        opWissel: _anderePlek,
                                        opRitsel: widget.ritsel?.blad,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (melding != null)
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            melding,
                                            style: const TextStyle(color: Colors.white, fontSize: 14),
                                          ),
                                        ),
                                        if (s.storing) ...[
                                          const SizedBox(width: 12),
                                          TextButton(
                                            autofocus: isTv,
                                            onPressed: () => unawaited(
                                              widget.dienst.zorg(widget.vraag, widget.albumId, openen: true),
                                            ),
                                            child: const Text('Probeer opnieuw', style: TextStyle(color: Colors.white)),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _balk(BoekjeStand s, bool een, int onderweg) {
    const zacht = TextStyle(color: Color(0xb3ffffff), fontSize: 12.5);
    final titel = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.vraag.album,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
        ),
        ListenableBuilder(
          listenable: regelaar,
          builder: (_, _) {
            final waar = _waar(een);
            final wat = s.boekje == null && s.bezig
                ? 'Boekje zoeken…'
                : onderweg > 0
                ? '$waar, nog $onderweg onderweg'
                : waar;
            return Text(
              wat,
              key: const ValueKey('boekje-waar'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: zacht,
            );
          },
        ),
      ],
    );
    // Minstens zo hoog, en hoger als de letters groot staan: op de tv op 1,35, op een gsm wat je zelf koos.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: isTv ? 44 : 56),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: isTv
                ? null
                : IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                    tooltip: 'Terug',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
          ),
          Expanded(child: titel),
          SizedBox(
            width: 56,
            child: isTv || s.boekje?.bestaat != true
                ? null
                : IconButton(
                    icon: Icon(_groter ? Icons.zoom_out_rounded : Icons.zoom_in_rounded, color: Colors.white),
                    tooltip: _groter ? 'Hele boekje' : 'Inzoomen',
                    onPressed: zoom,
                  ),
          ),
        ],
      ),
    );
  }
}
