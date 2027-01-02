/// Van een scan naar bladzijden: de rand van de scannerplaat eraf, in tweeën als het boekje open lag, en verkleinen.
///
/// Twee manieren met dezelfde uitkomst. De pc gebruikt ffmpeg: een origineel van 5700 punten breed kost daar een tiende van een
/// seconde. Een toestel dat het zelf moet doen, doet het in Dart op een eigen draad. Nooit via dart:ui: dat zet het beeld eerst
/// op de videokaart, en op de achtergrond van de pc liep het stuurprogramma daarop vast.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../beeldmaat.dart' show imageSize;
import 'paren.dart';
import 'schijf.dart';

typedef Maat = ({int w, int h});

/// Welk deel van de scan aan elke kant geen papier is, als deel van de breedte of de hoogte.
typedef Randen = ({double links, double boven, double rechts, double onder});

const Randen geenRanden = (links: 0, boven: 0, rechts: 0, onder: 0);

/// Knipt [scan] in de bladzijden van [naar], hoogstens [hoog] punten hoog. Null als de scan niet te lezen is; dan staat er niets.
typedef Knipper = Future<Map<Helft, Maat>?> Function(Uint8List scan, Map<Helft, File> naar, int hoog);

/// Breder dan dit is het geen scannerplaat meer maar een witte rand die bij het ontwerp hoort.
const _hoogstens = .05;

/// De breedte waarop naar de randen gekeken wordt.
const _kijkBreed = 600;

/// Zoekt aan elke kant een strook van één kleur die ophoudt bij een rechte lijn. Een marge met tekst erachter telt niet: daar
/// verandert maar een klein deel van de lijn.
Randen randen(Uint8List grijs, int w, int h) {
  if (w < 40 || h < 40 || grijs.length < w * h) return geenRanden;
  double kant(int lang, int diep, int Function(int i, int d) punt) {
    ({double midden, double spreiding}) lijn(int d) {
      var s = 0.0, k = 0.0;
      for (var i = 0; i < lang; i++) {
        final v = grijs[punt(i, d)];
        s += v;
        k += v * v;
      }
      final m = s / lang;
      return (midden: m, spreiding: math.sqrt(math.max(0, k / lang - m * m)));
    }

    final buiten = lijn(0);
    if (buiten.spreiding > 7) return 0;
    final grens = (diep * _hoogstens).floor();
    var d = 1;
    while (d <= grens) {
      final l = lijn(d);
      if (l.spreiding > 7 || (l.midden - buiten.midden).abs() > 8) break;
      d++;
    }
    if (d > grens || d + 2 >= diep) return 0;
    var anders = 0;
    for (var i = 0; i < lang; i++) {
      if ((grijs[punt(i, d + 2)] - buiten.midden).abs() > 12) anders++;
    }
    return anders > lang * .6 ? (d + 1) / diep : 0;
  }

  return (
    links: kant(h, w, (i, d) => i * w + d),
    boven: kant(w, h, (i, d) => d * w + i),
    rechts: kant(h, w, (i, d) => i * w + (w - 1 - d)),
    onder: kant(w, h, (i, d) => (h - 1 - d) * w + i),
  );
}

/// Waar [helft] ligt, als deel van de scan. De vouw ligt in het midden van het papier, niet van de scan.
({double x, double y, double w, double h}) _deel(Helft helft, Randen r) {
  final w = 1 - r.links - r.rechts, h = 1 - r.boven - r.onder;
  return switch (helft) {
    Helft.heel => (x: r.links, y: r.boven, w: w, h: h),
    Helft.links => (x: r.links, y: r.boven, w: w / 2, h: h),
    Helft.rechts => (x: r.links + w / 2, y: r.boven, w: w / 2, h: h),
  };
}

Knipper knipMetFfmpeg(String ffmpeg) => (scan, naar, hoog) async {
      if (naar.isEmpty) return const {};
      final basis = naar.values.first.path;
      final bron = File('$basis.scan');
      final delen = {for (final e in naar.entries) e.key: File('${e.value.path}.deel')};
      try {
        await bron.parent.create(recursive: true);
        await bron.writeAsBytes(scan);
        final kijk = await Process.run(
            ffmpeg,
            ['-v', 'error', '-i', bron.path, '-frames:v', '1', '-vf', 'scale=$_kijkBreed:-2:flags=area,format=gray', '-f', 'rawvideo', '-'],
            stdoutEncoding: null);
        final grijs = kijk.stdout as List<int>;
        if (kijk.exitCode != 0 || grijs.length < _kijkBreed * 40) return null;
        final r = randen(Uint8List.fromList(grijs), _kijkBreed, grijs.length ~/ _kijkBreed);
        String f(double v) => v.toStringAsFixed(5);
        final uit = await Process.run(ffmpeg, [
          '-v', 'error', '-y', '-i', bron.path, //
          for (final e in delen.entries) ...[
            '-frames:v', '1', '-vf',
            () {
              final d = _deel(e.key, r);
              return "crop=iw*${f(d.w)}:ih*${f(d.h)}:iw*${f(d.x)}:ih*${f(d.y)}:exact=1,scale=-2:'min($hoog,ih)':flags=lanczos";
            }(),
            // Zo blijft 99 % van de scan over. Met 4 en halve kleur was dat 84 tot 92 % (MAYHEM, 02-01-2027).
            '-q:v', '2', '-pix_fmt', 'yuvj444p', '-c:v', 'mjpeg', '-f', 'image2', '-update', '1', e.value.path,
          ],
        ]);
        if (uit.exitCode != 0) return null;
        final maten = <Helft, Maat>{};
        for (final e in delen.entries) {
          final m = _maatVanJpeg(await e.value.readAsBytes());
          if (m == null) return null;
          maten[e.key] = m;
        }
        for (final e in delen.entries) {
          await e.value.rename(naar[e.key]!.path);
        }
        return maten;
      } on Exception {
        return null;
      } finally {
        for (final x in [bron, ...delen.values]) {
          try {
            if (await x.exists()) await x.delete();
          } on Exception {
            // Een achtergebleven tijdelijk bestand ruimt de volgende poging op.
          }
        }
      }
    };

Maat? _maatVanJpeg(Uint8List b) {
  final d = img.JpegDecoder().startDecode(b);
  return d == null || d.width == 0 || d.height == 0 ? null : (w: d.width, h: d.height);
}

Future<Map<Helft, Maat>?> knipHier(Uint8List scan, Map<Helft, File> naar, int hoog) async {
  final delen = await _apart(scan, naar.keys.toList(), hoog);
  if (delen == null) return null;
  try {
    for (final (:helft, :jpg, maat: _) in delen) {
      final f = naar[helft]!;
      await f.parent.create(recursive: true);
      final deel = File('${f.path}.deel');
      await deel.writeAsBytes(jpg);
      await deel.rename(f.path);
    }
  } on FileSystemException {
    return null;
  }
  return {for (final d in delen) d.helft: d.maat};
}

/// Los van alles eromheen: een functie die naar een andere draad gaat, neemt mee waar ze in staat.
Future<List<({Helft helft, Uint8List jpg, Maat maat})>?> _apart(Uint8List scan, List<Helft> helften, int hoog) =>
    Isolate.run(() {
      try {
        var im = img.decodeImage(scan);
        if (im == null || im.width < 40 || im.height < 40) return null;
        im = img.bakeOrientation(im);
        final klein = im.width > _kijkBreed ? img.copyResize(im, width: _kijkBreed, interpolation: img.Interpolation.average) : im;
        final r = randen(_grijs(klein), klein.width, klein.height);
        return [
          for (final helft in helften)
            () {
              final d = _deel(helft, r);
              var p = img.copyCrop(im!,
                  x: (im.width * d.x).round(),
                  y: (im.height * d.y).round(),
                  width: (im.width * d.w).floor(),
                  height: (im.height * d.h).floor());
              if (p.height > hoog) p = img.copyResize(p, height: hoog, interpolation: img.Interpolation.average);
              return (helft: helft, jpg: img.encodeJpg(p, quality: 93, chroma: img.JpegChroma.yuv444), maat: (w: p.width, h: p.height));
            }(),
        ];
      } catch (_) {
        return null;
      }
    });

Uint8List _grijs(img.Image im) {
  final uit = Uint8List(im.width * im.height);
  var i = 0;
  for (final p in im) {
    uit[i++] = p.luminanceNormalized * 255 ~/ 1;
  }
  return uit;
}

/// [cd]: dit is een foto van de schijf zelf.
typedef Kijk = ({int w, int h, List<int> heel, List<int> links, List<int> rechts, List<List<int>> fijn, List<List<int>> net, bool cd});

/// Maat en grijswaarden van kleine kopieën, genoeg voor `stelSamen`. Null waar er geen beeld was.
Future<List<Kijk?>> bekijkScans(List<Uint8List?> kopieen) => Isolate.run(() => [for (final b in kopieen) b == null ? null : _bekijk(b)]);

typedef BewaardBlad = ({File blad, Helft helft, String vol});

/// Hoe hoog een bewaarde bladzijde is. Null als dat niet te lezen is.
Future<int?> hoogteVan(File blad) async {
  try {
    final b = BytesBuilder(copy: false);
    await blad.openRead(0, 64 * 1024).forEach(b.add);
    return b.length < 30 ? null : imageSize(b.takeBytes())?.h;
  } on FileSystemException {
    return null;
  }
}

/// Hoeveel bladzijden van een bewaard boekje er volgens de regels van nu niet in horen: cd's, een tweede reeks, een bladzijde
/// die opnieuw gescand is, en een voorkant die er twee keer in staat.
Future<int> kijkNa(List<BewaardBlad> bladen) => Isolate.run(() {
      var cds = 0;
      final over = <({int nr, BewaardBlad b, Kijk k})>[];
      for (final (i, b) in bladen.indexed) {
        Kijk? k;
        try {
          k = _bekijk(b.blad.readAsBytesSync());
        } on FileSystemException {
          continue;
        }
        if (k == null) continue;
        i > 0 && k.cd ? cds++ : over.add((nr: i, b: b, k: k));
      }
      final scans = <Scan>[];
      for (var i = 0; i < over.length; i++) {
        final x = over[i], y = i + 1 < over.length ? over[i + 1] : null;
        if (x.nr == 0) continue;
        if (x.b.helft == Helft.heel) {
          scans.add(Scan(nr: x.nr, soort: ScanSoort.boekje, w: 100, h: 100, heel: x.k.heel, fijn: x.k.fijn));
        } else if (x.b.helft == Helft.links && y != null && y.b.helft == Helft.rechts && y.b.vol == x.b.vol) {
          scans.add(Scan(
              nr: x.nr,
              soort: ScanSoort.boekje,
              w: 200,
              h: 100,
              links: x.k.heel,
              rechts: y.k.heel,
              fijn: [x.k.fijn.first, y.k.fijn.first]));
          i++;
        }
      }
      final laatste = over.lastOrNull;
      final voor = over.firstOrNull, achter = laatste != null && laatste.b.helft == Helft.links ? laatste : null;
      final dubbel = nogEens(scans,
          omslag: voor == null || achter == null
              ? null
              : Scan(
                  nr: 0,
                  soort: ScanSoort.boekje,
                  w: 200,
                  h: 100,
                  links: achter.k.heel,
                  rechts: voor.k.heel,
                  fijn: [achter.k.fijn.first, voor.k.fijn.first]));
      var weg = cds;
      // Bleef de opengevouwen omslag tussen de bladzijden liggen, dan stond de voorkant er twee keer.
      if (voor != null && voor.nr == 0 && achter == null) {
        final v = Scan(nr: 0, soort: ScanSoort.voor, w: 100, h: 100, heel: voor.k.heel, fijn: voor.k.fijn);
        if (scans.any((s) => !dubbel.containsKey(s.nr) && isOmslag(s, v))) weg++;
      }
      for (final s in scans) {
        if (dubbel.containsKey(s.nr)) weg += s.dubbel ? 2 : 1;
      }
      if (eersteLosse(scans) case final e? when over.first.nr == 0) {
        List<List<int>> stukken(int nr) => _stukken(bladen[nr].blad.readAsBytesSync());
        if (lijktHoes(stukken(0), stukken(e.nr)) > kEersteIsVoorkant) weg++;
      }
      return weg;
    });

/// Een voorkant voor `lijktHoes`: eerst helemaal, dan negen uitsneden van 92 % en negen van 83 %. Leeg als er geen beeld was.
/// Met [rechts] is het een dubbele scan, en zit de voorkant rechts.
Future<List<List<int>>> hoesStukken(Uint8List b, {bool rechts = false}) => Isolate.run(() => _stukken(b, rechts: rechts));

List<List<int>> _stukken(Uint8List b, {bool rechts = false}) {
  try {
    var im = img.decodeImage(b);
    if (im == null || im.width < 48 || im.height < 48) return const [];
    if (rechts) im = img.copyCrop(im, x: im.width - im.width ~/ 2, y: 0, width: im.width ~/ 2, height: im.height);
    final h = img.copyResize(im, width: 96, height: 96, interpolation: img.Interpolation.average);
    return [
      _vak(h),
      for (final maat in const [88, 80])
        for (final y in [0, (96 - maat) ~/ 2, 96 - maat])
          for (final x in [0, (96 - maat) ~/ 2, 96 - maat]) _vak(img.copyCrop(h, x: x, y: y, width: maat, height: maat)),
    ];
  } catch (_) {
    return const [];
  }
}

List<int> _vak(img.Image x, [int maat = 24]) =>
    _grijs(img.copyResize(x, width: maat, height: maat, interpolation: img.Interpolation.average));

Kijk? _bekijk(Uint8List b) {
  try {
    final im = img.decodeImage(b);
    if (im == null || im.width < 8 || im.height < 8) return null;
    final half = im.width ~/ 2;
    final l = img.copyCrop(im, x: 0, y: 0, width: half, height: im.height);
    final r = img.copyCrop(im, x: im.width - half, y: 0, width: half, height: im.height);
    final dubbel = im.width > im.height * 1.5, rand = randen(_grijs(im), im.width, im.height);
    return (
      w: im.width,
      h: im.height,
      heel: _vak(im),
      links: _vak(l),
      rechts: _vak(r),
      fijn: dubbel ? [_vak(l, kFijn), _vak(r, kFijn)] : [_vak(im, kFijn)],
      net: [
        for (final h in dubbel ? const [Helft.links, Helft.rechts] : const [Helft.heel])
          () {
            final d = _deel(h, rand);
            return _vak(img.copyCrop(im,
                x: (im.width * d.x).round(),
                y: (im.height * d.y).round(),
                width: (im.width * d.w).floor(),
                height: (im.height * d.h).floor()));
          }(),
      ],
      cd: isSchijf(im),
    );
  } catch (_) {
    return null;
  }
}
