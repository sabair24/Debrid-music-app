/// Google Afbeeldingen in een venster in de app, met onderaan een balk die zegt hoe groot de foto is die je ziet.
///
/// Saber, 19-12-2026: "het zou beter direct zijn in de app, door een zoek functie in de app en download full resolutie via de
/// app, met altijd de hoge resolutie indicatie eronder." Vraagt Google om toestemming of een controle, dan doe je die zelf in
/// het venster: de app klikt niets aan.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../artiestfoto.dart' show GevondenFoto;
import '../artiestfoto_kast.dart';
import '../foto_op_pagina.dart';
import '../fotomaat.dart';
import '../tv.dart' show isCompact;
import 'kleuren.dart';
import 'kopbewerker.dart' show oordeelKleur;

Future<GevondenFoto?> zoekFotoOpGoogle(BuildContext context, String woorden) =>
    Navigator.of(context, rootNavigator: true).push<GevondenFoto>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => FotoZoeken(woorden: woorden)));

/// Zo vaak na elkaar (elke 0,6 s) alleen een miniatuur: dan komt er geen grote meer. Een grote foto laden duurt tot vier seconden.
const int kKeerKlein = 9;

class FotoZoeken extends StatefulWidget {
  const FotoZoeken({super.key, required this.woorden});

  final String woorden;

  @override
  State<FotoZoeken> createState() => _FotoZoekenState();
}

class _FotoZoekenState extends State<FotoZoeken> {
  InAppWebViewController? _web;
  Timer? _klok;
  FotoOpPagina? _foto;
  bool _bezig = false, _kijkt = false;

  /// Hoe vaak na elkaar er alleen een miniatuur openstond.
  int _klein = 0;
  String? _fout;

  /// Alleen staande foto's. Op een gsm begint het zo (Saber, 19-12-2026, over een staande foto van 3 Doors Down naast drie
  /// uitsneden van een liggende: "de vierde vind ik het mooiste"): op volle hoogte past een groep daar alleen op een staande.
  late bool _staand = isCompact(context);

  Future<void> _andereVorm(bool staand) async {
    final web = _web;
    if (web == null) return;
    setState(() {
      _staand = staand;
      _foto = null;
      _klein = 0;
      _fout = null;
    });
    final nu = await web.getUrl();
    await web.loadUrl(
        urlRequest: URLRequest(url: WebUri.uri(googleAndereVorm(nu, widget.woorden, staand: staand))));
  }

  @override
  void initState() {
    super.initState();
    _klok = Timer.periodic(const Duration(milliseconds: 600), (_) => _kijk());
  }

  @override
  void dispose() {
    _klok?.cancel();
    super.dispose();
  }

  Future<void> _kijk() async {
    final web = _web;
    if (web == null || _kijkt || _bezig || !mounted) return;
    _kijkt = true;
    try {
      final uit = await web.evaluateJavascript(source: kZoekFotoOpPagina);
      if (!mounted) return;
      final f = leesFotoOpPagina(uit);
      final klein = alleenMiniatuur(uit) ? _klein + 1 : 0;
      if (f != _foto || (klein >= kKeerKlein) != (_klein >= kKeerKlein)) {
        setState(() {
          _foto = f;
          _klein = klein;
          _fout = null;
        });
      }
      _klein = klein;
    } catch (_) {/* de pagina wisselt net: de volgende keer */} finally {
      _kijkt = false;
    }
  }

  Future<void> _gebruik() async {
    final f = _foto;
    final web = _web;
    if (f == null || web == null || _bezig) return;
    setState(() {
      _bezig = true;
      _fout = null;
    });
    String? kenmerk;
    try {
      final k = await web.evaluateJavascript(source: 'navigator.userAgent');
      if (k is String && k.isNotEmpty) kenmerk = k;
    } catch (_) {/* dan zonder */}
    final r = await haalVolleFoto(f,
        web: (adres, van) => haalFotoNaastHetScherm(adres, van: van, kenmerk: kenmerk),
        uitPagina: (adres) => _uitPagina(web, adres));
    if (!mounted) return;
    if (r == null) {
      setState(() {
        _bezig = false;
        _fout = 'Deze site geeft de foto niet aan de app. Kies een andere.';
      });
      return;
    }
    Navigator.of(context).pop(r);
  }

  Future<Uint8List?> _uitPagina(InAppWebViewController web, String adres) async {
    try {
      final r = await web.callAsyncJavaScript(functionBody: '''
        const r = await fetch(adres, {credentials: 'include'});
        if (!r.ok) return null;
        const b = await r.blob();
        if (b.size > $kFotoHoogstensBytes) return null;
        return await new Promise((klaar) => {
          const l = new FileReader();
          l.onload = () => klaar(String(l.result).split(',')[1] || null);
          l.onerror = () => klaar(null);
          l.readAsDataURL(b);
        });
      ''', arguments: {'adres': adres}).timeout(const Duration(seconds: 20));
      final t = r?.value;
      return t is String && t.isNotEmpty ? base64Decode(t) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _terug() async {
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (gebeurd, _) {
          if (!gebeurd) unawaited(_terug());
        },
        child: Scaffold(
          backgroundColor: kAchtergrond,
          appBar: AppBar(
            backgroundColor: kPaneel,
            toolbarHeight: 48,
            leading: IconButton(
                tooltip: 'Terug', icon: const Icon(Icons.arrow_back_rounded), onPressed: () => unawaited(_terug())),
            title: const Text('Zoek een foto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            actions: [
              StaandKnop(staand: _staand, wissel: (v) => unawaited(_andereVorm(v))),
              IconButton(
                  key: const ValueKey('zoek-sluiten'),
                  tooltip: 'Sluiten',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop()),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(
                child: InAppWebView(
                  initialUrlRequest: URLRequest(
                      url: WebUri.uri(googleAfbeeldingen(widget.woorden, staand: _staand))),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    useShouldOverrideUrlLoading: true,
                    // Het kenmerk van het venster zelf, zoals in rutracker_login.dart: geen half nagemaakte browser.
                    userAgent: '',
                  ),
                  onWebViewCreated: (c) => _web = c,
                  // Een link naar een app (intent:, market:) doet hier niets.
                  shouldOverrideUrlLoading: (_, actie) async =>
                      const {'http', 'https', 'about', 'data', 'blob'}.contains(actie.request.url?.scheme.toLowerCase())
                          ? NavigationActionPolicy.ALLOW
                          : NavigationActionPolicy.CANCEL,
                  // "Bezoeken" wil een nieuw tabblad: hier blijft het in hetzelfde venster.
                  onCreateWindow: (c, actie) async {
                    final u = actie.request.url;
                    if (u != null && (u.scheme == 'https' || u.scheme == 'http')) {
                      unawaited(c.loadUrl(urlRequest: URLRequest(url: u)));
                    }
                    return false;
                  },
                  onReceivedError: (_, vraag, fout) {
                    if (mounted && (vraag.isForMainFrame ?? false) && fout.type != WebResourceErrorType.CANCELLED) {
                      setState(() => _fout = 'De pagina laadt niet: ${fout.description}');
                    }
                  },
                ),
              ),
              FotoZoekBalk(
                  foto: _foto, miniatuur: _klein >= kKeerKlein, bezig: _bezig, fout: _fout, gebruik: _gebruik),
            ]),
          ),
        ),
      );
}

/// Alleen staande foto's, of alles.
class StaandKnop extends StatelessWidget {
  const StaandKnop({super.key, required this.staand, required this.wissel});

  final bool staand;
  final ValueChanged<bool> wissel;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: staand ? 'Je ziet alleen staande foto\'s: die vullen de gsm' : 'Toon alleen staande foto\'s, voor de gsm',
        child: FilterChip(
          key: const ValueKey('zoek-staand'),
          avatar: staand ? null : Icon(Icons.crop_portrait_rounded, size: 18, color: kTekst),
          label: Text('Staand', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kTekst)),
          selected: staand,
          checkmarkColor: kTekst,
          selectedColor: kAccent.withValues(alpha: .28),
          backgroundColor: kPaneelHoog,
          side: BorderSide(color: staand ? kAccent : kLijn),
          onSelected: wissel,
        ),
      );
}

/// De balk onder de pagina: hoe groot de foto is die je ziet, of dat genoeg is, en "Gebruik deze".
class FotoZoekBalk extends StatelessWidget {
  const FotoZoekBalk(
      {super.key, required this.foto, this.miniatuur = false, required this.bezig, required this.fout, required this.gebruik});

  final FotoOpPagina? foto;

  /// Er staat een foto open, maar de site geeft hem niet groot.
  final bool miniatuur;
  final bool bezig;
  final String? fout;
  final VoidCallback gebruik;

  @override
  Widget build(BuildContext context) {
    final f = foto;
    final o = f == null ? null : fotoOordeel(f.breedte, f.hoogte);
    return Material(
      color: kPaneel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(children: [
          Expanded(
            child: fout != null
                ? Text(fout!,
                    key: const ValueKey('zoek-fout'),
                    maxLines: 3,
                    style: TextStyle(color: oordeelKleur(FotoOordeel.teKlein), fontSize: 13.5, fontWeight: FontWeight.w600))
                : f == null
                    ? Text(
                        miniatuur
                            ? 'Deze site geeft de foto alleen klein. Kies een andere.'
                            : 'Tik op een foto om hem groot te zien.',
                        maxLines: 3,
                        style: TextStyle(color: kGedempt, fontSize: 13.5))
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text('${f.breedte} × ${f.hoogte}',
                            style: TextStyle(color: kTekst, fontSize: 15, fontWeight: FontWeight.w700)),
                        Text(
                            o == FotoOordeel.teKlein
                                ? 'Te klein, wordt wazig'
                                : o == FotoOordeel.haarscherp
                                    ? 'Haarscherp op al je schermen'
                                    : o!.woord,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: oordeelKleur(o!), fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ]),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: const ValueKey('zoek-gebruik'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
            onPressed: f == null || bezig ? null : gebruik,
            child: bezig
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                : const Text('Gebruik deze'),
          ),
        ]),
      ),
    );
  }
}
