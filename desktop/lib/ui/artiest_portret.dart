/// De gekozen foto van een artiest in een vierkant vak: de rondjes in Nu speelt en de kaarten in de lijst met artiesten.
///
/// Tot 19-12-2026 keken die nooit naar wat Saber gekozen had: "Foto kiezen" veranderde de artiestpagina, en overal elders
/// bleef de foto van TheAudioDB staan.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../artiestfoto_haler.dart';
import '../beeldvorm.dart';
import '../beeldmaat.dart' show imageSize;
import 'kleuren.dart';
import 'kopfoto.dart';

/// "Geen foto": de eerste letters van de naam op een effen vlak (Saber, 19-12-2026: de foto mag ook weg).
class ZonderFoto extends StatelessWidget {
  const ZonderFoto({super.key, required this.naam, required this.maat, required this.hoek});

  final String naam;
  final double maat, hoek;

  static String letters(String naam) {
    final w = naam.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return '';
    return [w.first, if (w.length > 1) w.last].map((x) => x.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) => Container(
        width: maat,
        height: maat,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: kPaneelHoog, borderRadius: BorderRadius.circular(hoek)),
        child: Text(letters(naam),
            textScaler: TextScaler.noScaling,
            style: TextStyle(color: kGedempt, fontSize: maat * .34, fontWeight: FontWeight.w600, height: 1)),
      );
}

class GekozenPortret extends StatefulWidget {
  const GekozenPortret({
    super.key,
    required this.adres,
    required this.maat,
    required this.hoek,
    required this.terugval,
    this.uitsnede,
  });

  final String adres;
  final double maat, hoek;
  final KopInstelling? uitsnede;

  /// Wat er staat als niemand de gekozen foto nog heeft. Tot hij er is een leeg vlak: eerst de oude foto en dan de gekozen
  /// was een wissel die je zag.
  final WidgetBuilder terugval;

  @override
  State<GekozenPortret> createState() => _GekozenPortretState();
}

class _GekozenPortretState extends State<GekozenPortret> {
  Uint8List? _beeld;
  bool _mislukt = false;

  @override
  void initState() {
    super.initState();
    _haal();
  }

  @override
  void didUpdateWidget(GekozenPortret oud) {
    super.didUpdateWidget(oud);
    if (oud.adres != widget.adres) _haal();
  }

  void _haal() {
    final adres = widget.adres;
    final al = artiestFotoHaler.inGeheugen(adres, lang: kPortretLang);
    _mislukt = false;
    if (al != null) {
      _beeld = al;
      return;
    }
    // De vorige foto blijft staan tot de nieuwe er is: geen lege tegel ertussen.
    unawaited(artiestFotoHaler.haal(adres, lang: kPortretLang).then((b) {
      if (mounted && adres == widget.adres) {
        setState(() {
          _beeld = b ?? _beeld;
          _mislukt = b == null;
        });
      }
    }));
  }

  @override
  Widget build(BuildContext context) {
    final b = _beeld;
    if (b == null || _mislukt) {
      if (_mislukt) return widget.terugval(context);
      return Container(
        width: widget.maat,
        height: widget.maat,
        decoration: BoxDecoration(color: kPaneelHoog, borderRadius: BorderRadius.circular(widget.hoek)),
      );
    }
    final maat = imageSize(b);
    return SizedBox(
      width: widget.maat,
      height: widget.maat,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.hoek),
        child: KopFoto(
          beeld: b,
          smal: true,
          rond: true,
          bronMaat: maat == null ? null : Size(maat.w.toDouble(), maat.h.toDouble()),
          instelling: widget.uitsnede,
          direct: true,
        ),
      ),
    );
  }
}
