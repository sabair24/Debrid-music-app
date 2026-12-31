/// Welke foto staat er groot op een webpagina? Voor "Zoek op Google" in "Foto kiezen" (Saber, 19-12-2026).
///
/// **Geen namen van Googles pagina-onderdelen.** Die veranderen om de haverklap. Dit kijkt alleen naar wat je ziet: het grootste
/// beeld op het scherm dat geen miniatuur is. Daardoor werkt het ook op de website zelf.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'artiestfoto_kast.dart';
import 'beeldmaat.dart' show imageSize;

class FotoOpPagina {
  const FotoOpPagina({required this.adres, required this.breedte, required this.hoogte, this.groter = const [], this.pagina = ''});

  final String adres;
  final int breedte, hoogte;

  /// Andere adressen van dezelfde foto die groter kunnen zijn: de grootste uit `srcset`, en de link eromheen.
  final List<String> groter;

  /// De pagina waar hij op staat.
  final String pagina;

  @override
  bool operator ==(Object other) =>
      other is FotoOpPagina &&
      other.adres == adres &&
      other.breedte == breedte &&
      other.hoogte == hoogte &&
      other.pagina == pagina;
  @override
  int get hashCode => Object.hash(adres, breedte, hoogte, pagina);
}

/// Draait in de pagina en geeft tekst terug. Kijkt alleen: klikt niets aan en verandert niets.
///
/// Googles miniaturen komen van `gstatic.com` en zijn altijd klein; die tellen niet mee. Wat kleiner dan 120 punten op het
/// scherm staat (een logo, een knop) ook niet.
const String kZoekFotoOpPagina = r'''
(function () {
  try {
    var vb = window.innerWidth, vh = window.innerHeight, beste = null, vlak = 0, klein = false;
    var beelden = document.images;
    for (var i = 0; i < beelden.length; i++) {
      var b = beelden[i], u = b.currentSrc || b.src || '';
      if (!/^https?:/i.test(u) || !b.complete || b.naturalWidth < 200 || b.naturalHeight < 200) continue;
      var r = b.getBoundingClientRect();
      var w = Math.min(r.right, vb) - Math.max(r.left, 0), h = Math.min(r.bottom, vh) - Math.max(r.top, 0);
      if (w < 120 || h < 120) continue;
      var s = getComputedStyle(b);
      if (s.visibility === 'hidden' || parseFloat(s.opacity) === 0) continue;
      if (/(^|\.)gstatic\.com$/i.test(new URL(u).hostname)) { if (w > 250 && location.hash.length > 1) klein = true; continue; }
      if (w * h > vlak) { vlak = w * h; beste = b; }
    }
    if (!beste) return klein ? 'klein' : '';
    var adres = beste.currentSrc || beste.src, groter = [], top = 0, grootste = '';
    (beste.srcset || '').split(/,\s+/).forEach(function (d) {
      var m = d.trim().match(/^(\S+)\s+([\d.]+)[wx]$/);
      if (m && parseFloat(m[2]) > top) { top = parseFloat(m[2]); grootste = m[1]; }
    });
    function erbij(x) {
      try {
        var v = new URL(x, document.baseURI).href;
        if (/^https?:/i.test(v) && v !== adres && groter.indexOf(v) < 0) groter.push(v);
      } catch (e) {}
    }
    var a = beste.closest('a');
    if (a && /\.(jpe?g|png|webp)(\?|#|$)/i.test(a.href)) erbij(a.href);
    if (grootste) erbij(grootste);
    return JSON.stringify({adres: adres, w: beste.naturalWidth, h: beste.naturalHeight, groter: groter, pagina: location.href});
  } catch (e) { return ''; }
})()
''';

/// Staat er een foto open waarvan Google alleen zijn eigen miniatuur toont? Facebook en Instagram geven hem niet groot
/// (gezien op 19-12-2026). Tijdens het laden is dat ook even zo: pas na een paar keer kijken telt het.
bool alleenMiniatuur(Object? uit) => uit is String && uit.replaceAll('"', '') == 'klein';

/// Wat [kZoekFotoOpPagina] teruggaf, of null als er niets groots staat. Het ene venster geeft de tekst zelf, het andere nog eens
/// tussen aanhalingstekens.
FotoOpPagina? leesFotoOpPagina(Object? uit) {
  Object? j = uit;
  for (var i = 0; i < 2 && j is String; i++) {
    if (j.isEmpty) return null;
    try {
      j = jsonDecode(j);
    } catch (_) {
      return null;
    }
  }
  if (j is! Map) return null;
  final adres = j['adres'], w = j['w'], h = j['h'];
  if (adres is! String || w is! num || h is! num || w < 1 || h < 1) return null;
  final u = Uri.tryParse(adres);
  if (u == null || !fotoAdresMag(u)) return null;
  return FotoOpPagina(
    adres: adres,
    breedte: w.round(),
    hoogte: h.round(),
    groter: [for (final x in (j['groter'] as List?) ?? const []) if (x is String) x].take(2).toList(),
    pagina: j['pagina'] is String ? j['pagina'] as String : '',
  );
}

/// Waar Google begint: afbeeldingen, en alleen grote (`imgsz=l`). Met [staand] alleen foto's die hoger zijn dan breed.
///
/// Gemeten op 19-12-2026 met "3 doors down": zo zijn 200 van de 200 staand. Het oudere `tbs=isz:l,iar:t` houdt wel de grote
/// over, maar de vorm doet daar niets: 36 van de 200, evenveel als zonder.
Uri googleAfbeeldingen(String woorden, {bool staand = false}) =>
    Uri.https('www.google.com', '/search', {'udm': '2', 'imgsz': 'l', if (staand) 'imgar': 't', 'q': woorden});

/// Dezelfde zoekopdracht met een andere vorm. Wat je op de pagina zelf intikte ([nu]) telt voor [woorden].
Uri googleAndereVorm(Uri? nu, String woorden, {required bool staand}) {
  final zelf = nu != null && RegExp(r'(^|\.)google\.[a-z.]+$').hasMatch(nu.host) ? nu.queryParameters['q']?.trim() ?? '' : '';
  return googleAfbeeldingen(zelf.isEmpty ? woorden : zelf, staand: staand);
}

/// De foto [f] in volle grootte ophalen: de grootste van alle adressen die ervan bekend zijn. [uitPagina] vraagt hem aan de
/// pagina zelf, voor een site die hem alleen aan zijn eigen bezoeker geeft. Null als niemand hem geeft.
Future<({String adres, Uint8List bytes})?> haalVolleFoto(
  FotoOpPagina f, {
  required Future<Uint8List?> Function(String adres, String? van) web,
  Future<Uint8List?> Function(String adres)? uitPagina,
}) async {
  final p = Uri.tryParse(f.pagina);
  final van = p != null && p.hasScheme && p.host.isNotEmpty ? '${p.scheme}://${p.host}/' : null;
  ({String adres, Uint8List bytes})? beste;
  var vlak = 0;
  for (final adres in [...f.groter, f.adres]) {
    final u = Uri.tryParse(adres);
    if (u == null || !fotoAdresMag(u)) continue;
    // Is er al een die minstens zo groot is als wat er op het scherm staat, dan is de gewone niet meer nodig.
    if (adres == f.adres && vlak > f.breedte * f.hoogte) break;
    final b = await web(adres, van) ?? await uitPagina?.call(adres);
    if (b == null || waaromGeenFoto(b) != null) continue;
    final m = imageSize(b)!;
    if (m.w * m.h > vlak) {
      vlak = m.w * m.h;
      beste = (adres: adres, bytes: b);
    }
  }
  return beste;
}
