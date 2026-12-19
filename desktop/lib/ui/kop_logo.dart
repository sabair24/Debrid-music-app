// Het logo van een artiest in de kop van zijn pagina, in de kleur van de tekst.
//
// Saber, 27-10-2026: "de naam van de artist is te groot, en die mag vervangen worden door de iconen naam
// die ook in de now playing wordt gebruikt als die beschikbaar is bij de TheaudioDB". In het ontwerp
// koos hij het logo in de kleur van de tekst: de logo's van TheAudioDB zijn bijna altijd wit, en wit op
// de lichte pagina zie je niet.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Heeft dit beeld doorzichtige pixels? Alleen dan kan een logo in de kleur van de tekst: het kleuren
/// vult elke pixel die er staat, en een logo op een dichte achtergrond (een JPEG, een PNG zonder alfa)
/// wordt zo een egaal blok. Zo'n logo valt terug op de naam in letters.
///
/// Gelezen uit de kop van het bestand, zonder te decoderen: een PNG met alfa (kleursoort 4 of 6) of
/// met een tRNS-blok vóór de beelddata, en een WebP met de alfavlag (VP8X) of verliesvrij (VP8L).
bool heeftDoorzichtigheid(Uint8List b) {
  bool staat(int van, String tekst) {
    if (b.length < van + tekst.length) return false;
    for (var i = 0; i < tekst.length; i++) {
      if (b[van + i] != tekst.codeUnitAt(i)) return false;
    }
    return true;
  }

  if (b.length > 33 && b[0] == 0x89 && staat(1, 'PNG')) {
    final soort = b[25];
    if (soort == 4 || soort == 6) return true;
    // Grijs, RGB of een palet: doorzichtig alleen met een tRNS-blok, en dat staat vóór IDAT.
    var i = 8;
    while (i + 8 <= b.length) {
      final lengte = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
      if (staat(i + 4, 'tRNS')) return true;
      if (staat(i + 4, 'IDAT') || staat(i + 4, 'IEND') || lengte < 0) return false;
      i += 12 + lengte;
    }
    return false;
  }
  if (staat(0, 'RIFF') && staat(8, 'WEBP')) {
    if (staat(12, 'VP8X')) return b.length > 20 && (b[20] & 0x10) != 0;
    return staat(12, 'VP8L');
  }
  return false;
}

/// Verdwijnen de letters als dit logo één kleur krijgt? [rgba] is vier bytes per punt, niet voorvermenigvuldigd, op ongeveer
/// [_meetHoogte] hoog.
///
/// Saber, 19-12-2026, op de pagina van 3 Doors Down: een zwart blok waar het logo hoorde. Dat logo is een dichte oranje plaat
/// met de letters erin; alleen het randje eromheen is doorzichtig, en dat was voor [heeftDoorzichtigheid] genoeg. Wat je na
/// het kleuren nog ziet, zijn alleen de randen met het doorzichtige. Dus tellen we de randen die er BINNENIN zitten: hoeveel
/// daarvan liggen te ver van de buitenrand om er nog aan af te lezen te zijn. Een dun lijntje om een letter telt zo niet mee.
///
/// Gemeten over de 333 bewaarde logo's: 30 raken hun letters kwijt (Ace of Base, The Weeknd, blink-182, 50 Cent, Aqua), het
/// laagste daarvan op 0,34 en 0,67. Net eronder staan 2 Brothers (0,32 en 0,45: witte letters, die in hun eigen kleur op een
/// lichte pagina wegvallen) en Garou (0,28 en 0,53), en die lezen goed in de kleur van de tekst.
///
/// Vult het logo zijn hele rechthoek, dan wordt het hoe dan ook een blok: daar is één woordje op een grote plaat genoeg.
bool verliestLetters(Uint8List rgba, int breed, int hoog) {
  const ver = 4;
  int alfa(int x, int y) => rgba[(y * breed + x) * 4 + 3];
  double licht(int x, int y) {
    final i = (y * breed + x) * 4;
    return .2126 * rgba[i] + .7152 * rgba[i + 1] + .0722 * rgba[i + 2];
  }

  // Hoeveel doorzichtige punten er links en boven van elk punt liggen: zo kost "is er een in de buurt" vier optellingen.
  final som = Int32List((breed + 1) * (hoog + 1));
  for (var y = 0; y < hoog; y++) {
    var rij = 0;
    for (var x = 0; x < breed; x++) {
      if (alfa(x, y) < 90) rij++;
      som[(y + 1) * (breed + 1) + x + 1] = som[y * (breed + 1) + x + 1] + rij;
    }
  }
  bool bijDeRand(int x, int y) {
    final x0 = (x - ver).clamp(0, breed), x1 = (x + ver + 1).clamp(0, breed);
    final y0 = (y - ver).clamp(0, hoog), y1 = (y + ver + 1).clamp(0, hoog);
    int s(int a, int b) => som[b * (breed + 1) + a];
    return s(x1, y1) - s(x0, y1) - s(x1, y0) + s(x0, y0) > 0;
  }

  var buiten = 0, binnen = 0, kwijt = 0, dicht = 0;
  var links = breed, rechts = -1, boven = hoog, onder = -1;
  for (var y = 0; y < hoog; y++) {
    for (var x = 0; x < breed; x++) {
      final a = alfa(x, y);
      if (a >= 128) {
        dicht++;
        if (x < links) links = x;
        if (x > rechts) rechts = x;
        if (y < boven) boven = y;
        onder = y;
      }
      for (final (dx, dy) in const [(2, 0), (0, 2)]) {
        if (x + dx >= breed || y + dy >= hoog) continue;
        final b = alfa(x + dx, y + dy);
        if (a >= 200 && b >= 200) {
          if ((licht(x, y) - licht(x + dx, y + dy)).abs() <= 60) continue;
          binnen++;
          if (!bijDeRand(x + dx ~/ 2, y + dy ~/ 2)) kwijt++;
        } else if ((a >= 200 && b < 90) || (b >= 200 && a < 90)) {
          buiten++;
        }
      }
    }
  }
  final randen = binnen + buiten;
  if (randen == 0) return false;
  if (dicht >= (rechts - links + 1) * (onder - boven + 1) * .95) return kwijt / randen >= .05;
  return kwijt / randen >= .33 && binnen / randen >= .6;
}

const _meetHoogte = 96;
final _eigenKleur = Expando<bool>('logo-eigen-kleur');

/// Houdt dit logo zijn eigen kleuren ([verliestLetters])? Null zolang [meetLogoKleur] het nog niet bekeek.
bool? logoEigenKleur(Uint8List logo) => _eigenKleur[logo];

/// Bekijkt [logo], één keer per bytes-object (`CoverEnricher.artistArt` geeft steeds hetzelfde). Een bestand dat geen beeld is,
/// krijgt de kleur van de tekst: dan staat de naam er in letters.
Future<bool> meetLogoKleur(Uint8List logo) async {
  if (_eigenKleur[logo] case final al?) return al;
  var eigen = false;
  try {
    final codec = await ui.instantiateImageCodec(logo, targetHeight: _meetHoogte);
    final beeld = (await codec.getNextFrame()).image;
    final rgba = await beeld.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (rgba != null) eigen = verliestLetters(rgba.buffer.asUint8List(), beeld.width, beeld.height);
    beeld.dispose();
    codec.dispose();
  } catch (_) {/* geen beeld */}
  return _eigenKleur[logo] = eigen;
}

/// Het logo, links uitgelijnd, hoogstens [hoogte] hoog en [breedte] breed. In [kleur], of in zijn eigen kleuren als de letters
/// anders verdwijnen ([verliestLetters]). Kan het niet getekend worden (een kapot bestand), dan [terugval] — de naam in letters.
class KopLogo extends StatefulWidget {
  const KopLogo({
    super.key,
    required this.logo,
    required this.kleur,
    required this.hoogte,
    required this.breedte,
    required this.terugval,
  });

  final Uint8List logo;
  final Color kleur;
  final double hoogte, breedte;
  final Widget terugval;

  @override
  State<KopLogo> createState() => _KopLogoState();
}

class _KopLogoState extends State<KopLogo> {
  @override
  void initState() {
    super.initState();
    unawaited(_meet());
  }

  @override
  void didUpdateWidget(KopLogo oud) {
    super.didUpdateWidget(oud);
    if (!identical(oud.logo, widget.logo)) unawaited(_meet());
  }

  Future<void> _meet() async {
    if (logoEigenKleur(widget.logo) != null) return;
    await meetLogoKleur(widget.logo);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final eigen = logoEigenKleur(widget.logo);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.hoogte, maxWidth: widget.breedte),
      child: Image.memory(
        widget.logo,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        color: eigen == true ? null : widget.kleur,
        colorBlendMode: eigen == true ? null : BlendMode.srcIn,
        // De HOOGTE begrenst, niet de breedte: een woordmerk is breed en laag (zie ook het logo in Nu speelt).
        cacheHeight: (widget.hoogte * dpr).ceil(),
        gaplessPlayback: true,
        // Nog niet bekeken: zijn plaats wel, het beeld nog niet. Anders flitst een plaat eerst als een zwart blok voorbij.
        frameBuilder: (_, kind, __, ___) => Opacity(opacity: eigen == null ? 0 : 1, child: kind),
        errorBuilder: (_, __, ___) => widget.terugval,
      ),
    );
  }
}
