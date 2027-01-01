/// Alleen de cd op een foto van een cd.
///
/// Saber, 01-01-2027, bij *The Essential Gipsy Kings* (gefotografeerd in zijn oranje doosje): "dit moet perfect kunnen
/// gedaan worden dat de app automatisch adjust doet dat enkel echt de cd (grijs) wordt getoond". De schijf die je ziet
/// draaien is altijd het grootste rondje midden in de foto, met een gat van 15 op 120. Ligt de cd daar kleiner, scheef of
/// schuin in, dan draait er een rand doosje, deksel of tafel mee.
///
/// [rechteCd] zoekt de buitenrand, de druk en het gat, en maakt een foto waarin de cd precies dat rondje vult, met overal
/// hetzelfde randje plastic ([_kPlastic]). Wat niet zeker is, blijft zoals het was.
///
/// Gemeten op 01-01-2027 op alle 1976 cd-foto's van de pc, met het oog nagekeken: 778 waren al uitgeknipt (TheAudioDB), van
/// de andere 1198 worden er 1131 netter, en 67 zijn geen cd: hoezen, cassettes en lp-labels. De drempels staan bij de regel
/// waar ze over gaan. In de echte app bleef bij Gipsy Kings nog een oranje boogje over ([_zonderPlastic]); dat raakt 3 van
/// die 1976.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Het merk in een bijgesneden foto, als opmerking in de jpg zelf. Zo gaat het overal mee: naar schijf, naar de gsm, door
/// een isolate. Zonder merk zou een toestel de foto van de pc nog eens bijsnijden, en dan op de eerste ring in de druk. Het
/// merk blijft hetzelfde als de regel verandert: een toestel heeft de scan niet, en kan het niet overdoen.
final _merk = ascii.encode('cd-uitsnede 1');

/// Is deze foto al bijgesneden?
bool isRechteCd(Uint8List b) {
  final eind = math.min(b.length - _merk.length, 64);
  for (var i = 0; i <= eind; i++) {
    var j = 0;
    while (j < _merk.length && b[i + j] == _merk[j]) {
      j++;
    }
    if (j == _merk.length) return true;
  }
  return false;
}

/// [b] met het merk erin: hier valt niets meer te doen. Iets anders dan een jpg komt terug zoals het is.
Uint8List metCdMerk(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8 || isRechteCd(b)) return b;
  return (BytesBuilder(copy: false)
        ..add([0xFF, 0xD8, 0xFF, 0xFE, 0, _merk.length + 2])
        ..add(_merk)
        ..add(Uint8List.sublistView(b, 2)))
      .takeBytes();
}

/// De foto met alleen de cd, of null als hij al uitgeknipt is of de cd niet zeker te vinden is.
///
/// Rekent een halve seconde of meer op een grote scan: roep dit in een isolate aan.
Uint8List? rechteCd(Uint8List bytes) {
  if (isRechteCd(bytes)) return null;
  try {
    var im = img.decodeImage(bytes);
    if (im == null || im.width < 64 || im.height < 64) return null;
    // Al uitgeknipt, met doorzichtige hoeken (TheAudioDB: 764 van de 1976 op de pc). Als jpg kreeg hij een zwarte rand.
    if (_doorzichtig(im)) return null;
    if (im.numChannels != 3 || im.format != img.Format.uint8 || im.hasPalette) {
      im = im.convert(format: img.Format.uint8, numChannels: 3);
    }
    final v = _vorm(im);
    return v == null ? null : metCdMerk(img.encodeJpg(_uitsnede(im, _opDeDruk(im, v)), quality: 92));
  } catch (_) {
    return null;
  }
}

bool _doorzichtig(img.Image im) {
  if (!im.hasAlpha && !(im.palette?.numChannels == 4)) return false;
  final w = im.width - 1, h = im.height - 1;
  for (final (x, y) in [(0, 0), (w, 0), (0, h), (w, h), (im.width ~/ 2, im.height ~/ 2)]) {
    if (im.getPixel(x, y).aNormalized < .98) return true;
  }
  return false;
}

/// Waar de cd ligt, in beeldpunten van de foto. De rand is een rondje dat mag meebuigen: `straal + e·cos 2t + f·sin 2t`.
/// [binnen]: tot hoever van die rand de foto meegaat.
typedef _Vorm = ({double mx, double my, double straal, double e, double f, double gx, double gy, double gat, double binnen});

/// De druk van een cd loopt nooit tot op de rand: er zit nog een randje plastic omheen. In een scan is dat scheef, en bruin of
/// zwart van wat eronder lag (Jesse McCartney). Saber, 01-01-2027: "de cd afbeeldingen van de audioDB zijn altijd goed (...)
/// altijd perfect afgelijnd". Die hebben allemaal hetzelfde randje, gemeten op 698 van de 766 op de pc: de druk tot .972 en het
/// plastic tot .994, in (226, 227, 227) voor 70% dekkend. Een jpg kan niet doorschijnen, dus hier zoals het op het scherm
/// staat: op een donkere achtergrond.
const _kDruk = .978;
const _kPlastic = (168, 169, 171);

/// Het gat van een cd: 15 op 120 mm. Zo tekent `_DiscClipper` (main.dart) het ook.
const _kGat = 15 / 120;

/// De foto zoals hij recht van boven genomen zou zijn. Elke rechte lijn op de cd blijft recht: er wordt alleen gekanteld en
/// verschoven, zoals een camera dat doet. Vóór 01-01-2027 schoof elk punt langs zijn straal, en boog de tekst mee.
img.Image _uitsnede(img.Image im, _Vorm v) {
  final bron = im.getBytes(order: img.ChannelOrder.rgb), w = im.width, h = im.height;
  final n = (2 * v.straal / _kDruk).round().clamp(64, 2400);
  final uit = Uint8List(n * n * 3);
  final binnen = v.binnen;
  // Waar het gat ligt als de rand een zuiver rondje is: de kanteling brengt het midden daarheen, en laat de rand liggen (op een
  // duizendste na, want verder dan .045 ligt het gat nooit).
  final xx = (v.straal + v.e) * binnen, yy = (v.straal - v.e) * binnen, xy = v.f * binnen, det = xx * yy - xy * xy;
  final hx = ((v.gx - v.mx) * yy - (v.gy - v.my) * xy) / det, hy = ((v.gy - v.my) * xx - (v.gx - v.mx) * xy) / det;
  final kleur = Float64List(3);
  // De kleur op [r] van het midden, in de richting ([c], [s]).
  void lees(double r, double c, double s) {
    final ux = r * c, uy = r * s, diep = 1 + ux * hx + uy * hy, px = (ux + hx) / diep, py = (uy + hy) / diep;
    final bx = (v.mx + xx * px + xy * py).clamp(0.0, w - 1.001), by = (v.my + xy * px + yy * py).clamp(0.0, h - 1.001);
    final x0 = bx.toInt(), y0 = by.toInt(), fx = bx - x0, fy = by - y0, p = (y0 * w + x0) * 3, q = p + w * 3;
    for (var k = 0; k < 3; k++) {
      final boven = bron[p + k] + (bron[p + 3 + k] - bron[p + k]) * fx;
      final onder = bron[q + k] + (bron[q + 3 + k] - bron[q + k]) * fx;
      kleur[k] = boven + (onder - boven) * fy;
    }
  }

  // Waar de tafel door de naaf schijnt, loopt de kleur van de druk ernaast door tot het gat: per graad, egaal over 15 graden
  // aan elke kant.
  final naaf = v.gat > _kGat ? Float64List(360 * 3) : null;
  if (naaf != null) {
    for (var i = 0; i < 360; i++) {
      for (var ring = 0; ring < 3; ring++) {
        lees(v.gat + .004 * ring, math.cos(i * math.pi / 180), math.sin(i * math.pi / 180));
        for (var j = i - 15; j <= i + 15; j++) {
          for (var k = 0; k < 3; k++) {
            naaf[j % 360 * 3 + k] += kleur[k] / (3 * 31);
          }
        }
      }
    }
  }
  var o = 0;
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final dx = (x - n / 2 + .5) / (n / 2), dy = (y - n / 2 + .5) / (n / 2);
      final van = _lang(dx, dy), c = van == 0 ? 1.0 : dx / van, s = van == 0 ? 0.0 : dy / van, ver = van / _kDruk;
      // Het plastic, ook voorbij de rand: daar mengt het scherm zijn zachte randje mee.
      final plastic = ((van - _kDruk) * n / 2 + .5).clamp(0.0, 1.0);
      if (naaf == null || ver >= v.gat) {
        lees(math.min(ver, 1.0), c, s);
      } else {
        final i = (math.atan2(s, c) * 180 / math.pi).round() % 360 * 3;
        kleur.setRange(0, 3, naaf, i);
      }
      for (final (k, p) in [_kPlastic.$1, _kPlastic.$2, _kPlastic.$3].indexed) {
        uit[o++] = (kleur[k] + (p - kleur[k]) * plastic).round();
      }
    }
  }
  return img.Image.fromBytes(width: n, height: n, bytes: uit.buffer, numChannels: 3);
}

_Vorm? _vorm(img.Image im) {
  final schaal = math.min(1.0, 320 / math.max(im.width, im.height));
  final klein = schaal == 1
      ? im
      : img.copyResize(im,
          width: math.max(2, (im.width * schaal).round()),
          height: math.max(2, (im.height * schaal).round()),
          interpolation: img.Interpolation.average);
  final b = _Beeld(klein);
  final (sx, sy) = b.midden();
  // Ruimer zoeken pas als het strenge niets oplevert: bij een foto die al goed ging, kiest het soms een mindere rand.
  final g = _zeker(b, sx, sy, ruim: false) ?? _zeker(b, sx, sy, ruim: true);
  if (g == null) return null;
  final fx = im.width / b.w, fy = im.height / b.h;
  return (
    mx: (g.mx + .5) * fx - .5,
    my: (g.my + .5) * fy - .5,
    straal: g.straal * fx,
    e: g.e * fx,
    f: g.f * fx,
    gx: (g.gx + .5) * fx - .5,
    gy: (g.gy + .5) * fy - .5,
    gat: g.gat,
    // Net binnen de rand: het randje zelf is half ondergrond.
    binnen: .985,
  );
}

/// De cd op [b], als het er zeker een is.
///
/// [ruim]: voor een cd die krap of schuin gefotografeerd is, of met een witte naaf op een wit deksel (Jordy, Phil Collins, Lara
/// Fabian). Dat gaf er 46 bij op de foto's waar eerst niets op gevonden werd.
_Gevonden? _zeker(_Beeld b, double sx, double sy, {required bool ruim}) {
  // Ook vanuit het midden van de foto zelf: bij een drukke cd wijzen de strepen in de druk soms ergens anders heen.
  _Gevonden? g;
  for (final (x, y) in {(sx, sy), (b.w / 2 - .5, b.h / 2 - .5)}) {
    final nu = _vanuit(b, x, y, ruim);
    if (nu != null && (g == null || nu.score > g.score)) g = nu;
  }
  // Het gat hoort in het midden. Anders is het een rondje in de druk, of helemaal geen cd.
  if (g == null || g.scheef > (ruim ? .065 : .045)) return null;
  // Een klein rondje mag alleen als er aan de andere kant van de rand echt iets anders ligt.
  return g.straal < .44 * math.min(b.w, b.h) && g.gelijk > .5 ? null : g;
}

/// [v] met de rand op de DRUK in plaats van op de buitenkant van de cd, als daar nog plastic tussen te zien is.
///
/// Op een scan staat dat plastic aan één kant breder dan aan de andere, met de schaduw van de rand erbij. De druk ligt altijd
/// om het gat; van daaruit gezien is hij een zuivere ring. De binnenste ring die aan alles voldoet, is het ([_drukring]).
///
/// Gemeten op dezelfde foto's, met het oog nagekeken op rollen van de rand: bij 1081 is er zo'n ring, en bij 18 een die
/// niet overal goed te zien is.
_Vorm _opDeDruk(img.Image im, _Vorm v) {
  final schaal = _maat / v.straal;
  final b = _Beeld(img.copyResize(im,
      width: (im.width * schaal).round(),
      height: (im.height * schaal).round(),
      interpolation: schaal < 1 ? img.Interpolation.average : img.Interpolation.linear));
  final fx = im.width / b.w, fy = im.height / b.h;
  final ox = (v.mx + .5) / fx - .5, oy = (v.my + .5) / fy - .5;
  final midden = {((v.gx + .5) / fx - .5, (v.gy + .5) / fy - .5), (ox, oy)};
  // Op een schuine foto ontbreekt er soms een stukje aan de ring (Gipsy Kings). Die telt als hij verder heel duidelijk is, en
  // er geen hele ring is.
  for (final (cx, cy, heel) in [for (final h in [true, false]) for (final (x, y) in midden) (x, y, h)]) {
    final p = _drukring(b, cx, cy, [_maat, ox - cx, oy - cy, v.e / fx, v.f / fx], heel: heel);
    if (p == null) continue;
    return (
      mx: (cx + p[1] + .5) * fx - .5,
      my: (cy + p[2] + .5) * fy - .5,
      straal: p[0] * fx,
      e: p[3] * fx,
      f: p[4] * fx,
      gx: v.gx,
      gy: v.gy,
      gat: v.gat == _kGat ? _kGat : v.gat * _maat / p[0],
      // Hier ligt geen ondergrond tegenaan, en kleine letters staan soms op een haar van de rand. Een schuine foto past nooit
      // helemaal op een ring.
      binnen: heel ? .996 : .99,
    );
  }
  return v;
}

/// Zo groot is de straal van de cd als naar de druk gezocht wordt.
const _maat = 450.0;

/// De ring waar de druk ophoudt en het plastic begint, gezien vanuit ([cx], [cy]). [rand] is de buitenkant van de cd.
List<double>? _drukring(_Beeld b, double cx, double cy, List<double> rand, {required bool heel}) {
  final n = (1.08 * _maat).toInt(), s = _Stralen(b, cx, cy, n);
  final tafel = _midden(s.zone((i, q) => q >= _straalOp(rand, i) + .03 * _maat));
  _Kleur? gedrukt;
  for (final r in s.ringen(.89 * _maat, 1.03 * _maat, n.toDouble())) {
    final p = r.p, d = p[0] / _maat;
    // Dieper dan een twintigste is altijd druk: bedrukt wordt een cd tot 116 van de 120 mm of verder.
    if (d < .95 || d > 1.01) continue;
    if (r.dekking < (heel ? .96 : .85) || r.kracht < (heel ? 20 : 45)) continue;
    // Buiten de ring is het in elke richting anders dan er vlak binnen.
    var anders = 0, geteld = 0;
    for (var i = 0; i < _hoeken; i++) {
      final f = _straalOp(p, i).round(), tot = math.min(n - 1, math.max(f + 8, _straalOp(rand, i).round() - 3));
      if (f + 8 >= n || s.inBeeld[(f + 5) * _hoeken + i] == 0) continue;
      final binnen = _middelste([for (var q = f - 11; q <= f - 4; q++) s._op(q, i)]);
      for (var q = f + 3; q <= tot; q++) {
        geteld++;
        if (_verschil(_kleur(s._op(q, i)), binnen) > 25) anders++;
      }
    }
    if (geteld < 400 || anders < .55 * geteld) continue;
    // Na een gekleurde ring pas waar die rondom op is. Anders gaat de snede er schuin doorheen (Daft Punk).
    if (gedrukt != null && _deelErvan(s, p, 3, (k) => _verschil(k, gedrukt!) < 50) > .1) continue;
    final ring = _gekleurdeRing(s, p, ((1 - d) * _maat - 2).round(), tafel);
    if (ring != null) {
      // Is de druk ernaast net zo gekleurd, dan is het geen ring maar een cd in één kleur.
      final ernaast = _midden(s.zone((i, q) => q >= _straalOp(p, i) - 11 && q <= _straalOp(p, i) - 4));
      if (_verschil(ring, ernaast) > 90) gedrukt = ring;
      continue;
    }
    // Staan er letters in, dan is het druk. Een rafelig randje plastic komt ook boven de 5, maar is dan helemaal anders.
    final tekst = _letters(b, cx, cy, p, 2, math.max(9, ((1 - d) * _maat - 1).round()));
    if (tekst >= 5 && !(d >= .965 && tekst < 10 && anders >= (heel ? .97 : .85) * geteld)) continue;
    return heel ? _voorbijDeLetters(b, cx, cy, s, p) : _laatsteDruk(s, p, 10, krap: true) ?? p;
  }
  return null;
}

/// De kleur van de ring die binnen [breed] punten buiten [p] ligt, als het één felle kleur is. Die is gedrukt (Motown,
/// Polydor), tenzij het de tafel is die door het plastic schijnt.
_Kleur? _gekleurdeRing(_Stralen s, List<double> p, int breed, _Kleur? tafel) {
  var dik = 0;
  for (var j = 3; j <= math.max(8, breed); j++) {
    final rond = [
      for (var i = 0; i < _hoeken; i++)
        if (_straalOp(p, i).round() + j < s.n) _kleur(s._op(_straalOp(p, i).round() + j, i)),
    ];
    final m = _midden([for (final k in rond) k.$1.toInt() << 16 | k.$2.toInt() << 8 | k.$3.toInt()]);
    if (m == null || _bont(m) < 45) continue;
    if (tafel != null && _bont(tafel) >= 35 && _tintVerschil(m, tafel) < 40) continue;
    // Een paar punten breed en flets is het de schaduw van de rand.
    if (_deelErvan(s, p, j, (k) => _bont(k) >= 40 && _tintVerschil(k, m) < 25) >= .9 && ++dik == 3) return m;
  }
  return null;
}

/// Voor welk deel van de rondte [zo] klopt, [j] punten buiten [p].
double _deelErvan(_Stralen s, List<double> p, int j, bool Function(_Kleur) zo) {
  var zelfde = 0, geteld = 0;
  for (var i = 0; i < _hoeken; i++) {
    final q = _straalOp(p, i).round() + j;
    if (q >= s.n) continue;
    geteld++;
    if (zo(_kleur(s._op(q, i)))) zelfde++;
  }
  return geteld == 0 ? 0 : zelfde / geteld;
}

/// Hoeveel letters er tussen [van] en [tot] punten buiten [p] staan: 0 is niets, vanaf een punt of 5 is het tekst.
///
/// Een letter is een streep die over zijn hele hoogte doorloopt, met iets anders links en rechts ervan. Dus telkens vijf punten
/// naar buiten toe samen, naast die van .6 graden verder. Spikkels en krasjes middelen daarin uit.
double _letters(_Beeld b, double cx, double cy, List<double> p, int van, int tot) {
  const rondom = 600;
  final diep = tot - van, k = Float32List(rondom * diep * 3);
  for (var g = 0; g < rondom; g++) {
    final h = g * 2 * math.pi / rondom, c = math.cos(h), s = math.sin(h);
    final q = p[0] + p[1] * c + p[2] * s + p[3] * math.cos(2 * h) + p[4] * math.sin(2 * h);
    for (var j = 0; j < diep; j++) {
      final x = (cx + (q + van + j) * c).clamp(0.0, b.w - 1.001), y = (cy + (q + van + j) * s).clamp(0.0, b.h - 1.001);
      final x0 = x.toInt(), y0 = y.toInt(), fx = x - x0, fy = y - y0, o = (y0 * b.w + x0) * 3, u = o + b.w * 3;
      for (var c = 0; c < 3; c++) {
        final boven = b.k[o + c] * (1 - fx) + b.k[o + 3 + c] * fx, onder = b.k[u + c] * (1 - fx) + b.k[u + 3 + c] * fx;
        k[(g * diep + j) * 3 + c] = boven * (1 - fy) + onder * fy;
      }
    }
  }
  var meest = 0.0;
  for (var j = 0; j + 5 <= diep; j++) {
    final vijf = Float32List(rondom * 3);
    for (var g = 0; g < rondom; g++) {
      for (var c = 0; c < 3; c++) {
        for (var q = j; q < j + 5; q++) {
          vijf[g * 3 + c] += k[(g * diep + q) * 3 + c] / 5;
        }
      }
    }
    var som = 0.0;
    for (var g = 0; g < rondom; g++) {
      var sprong = 0.0;
      for (var c = 0; c < 3; c++) {
        final l = vijf[(g + rondom - 1) % rondom * 3 + c], r = vijf[(g + 1) % rondom * 3 + c];
        sprong = math.max(sprong, (2 * vijf[g * 3 + c] - l - r).abs() / 2);
      }
      som += sprong;
    }
    meest = math.max(meest, som / rondom);
  }
  return meest;
}

/// Kleine letters vlak binnen de rand trekken de ring naar zich toe, en dan gaat de snede er middendoor (Roch Voisine). Dan ligt
/// de rand op de laatste druk. Alleen als daar geen letters meer op de lijn liggen: bij een gewone rand brengt dit een streepje
/// plastic terug.
List<double> _voorbijDeLetters(_Beeld b, double cx, double cy, _Stralen s, List<double> p) {
  final nu = _letters(b, cx, cy, p, -6, -1);
  if (nu < 8) return p;
  final verder = _laatsteDruk(s, p, 3);
  if (verder == null || verder[0] <= p[0] + 1.5 || verder[0] >= 1.01 * _maat) return p;
  return _letters(b, cx, cy, verder, -6, -1) <= .5 * nu ? verder : p;
}

/// De ring door de punten waar de kleur van de druk voor het laatst voorkomt, van [terug] punten binnen [p] tot tien erbuiten.
/// Null als die punten niet samen op een ring liggen. [krap]: een schuine cd past nooit helemaal op een ring, en dan blijft er
/// aan één kant een streepje rand staan (Gipsy Kings); de ring gaat zoveel naar binnen dat dat er niet meer in ligt.
List<double>? _laatsteDruk(_Stralen s, List<double> p, int terug, {bool krap = false}) {
  final laatst = Float64List(_hoeken), w = Float64List(_hoeken), mee = List.filled(_hoeken, false);
  for (var i = 0; i < _hoeken; i++) {
    final f = _straalOp(p, i).round();
    if (f + 11 >= s.n || s.inBeeld[(f + 5) * _hoeken + i] == 0) continue;
    final druk = _middelste([
      for (var j = -3; j <= 3; j++)
        for (var q = f - terug - 21; q <= f - terug - 1; q++) s._op(q, (i + j) % _hoeken),
    ]);
    laatst[i] = f - terug.toDouble();
    for (var q = f - terug; q <= f + 10; q++) {
      if (_verschil(_kleur(s._op(q, i)), druk) < 25) laatst[i] = q + .5;
    }
    mee[i] = true;
    w[i] = 1;
  }
  var ring = p;
  for (var keer = 0; keer < 10; keer++) {
    ring = _pas(laatst, w, 5);
    for (var i = 0; i < _hoeken; i++) {
      final mis = laatst[i] - _straalOp(ring, i);
      w[i] = mee[i] ? 1 / (1 + mis * mis) : 0;
    }
  }
  final raak = [for (var i = 0; i < _hoeken; i++) if (mee[i] && (laatst[i] - _straalOp(ring, i)).abs() <= 1.5) i].length;
  if (raak < .75 * mee.where((m) => m).length) return null;
  if (!krap) return ring;
  // Verder dan zes punten is het geen rand, maar een plaatje in de druk dat tot aan de rand loopt.
  final over = [
    for (var i = 0; i < _hoeken; i++)
      if (mee[i] && _straalOp(ring, i) - laatst[i] < 6) _straalOp(ring, i) - laatst[i],
  ]..sort();
  // Een punt extra, want de overgang zelf is ook al geen druk meer.
  return [ring[0] - math.max(0, over[(.98 * over.length).floor()] + 1), ...ring.skip(1)];
}

/// Wat er vanuit één midden gevonden is, in beeldpunten van het kleine beeld.
typedef _Gevonden = ({
  double score,
  double mx,
  double my,
  double straal,
  double e,
  double f,
  double gx,
  double gy,
  // De maat van het gat, in delen van de straal: [_kGat], of ruimer als de ondergrond door de doorzichtige naaf schijnt.
  double gat,
  // Hoe ver het gat van het midden ligt, in delen van de straal.
  double scheef,
  // De breedste strook die nu naast de cd te zien is, in delen van het getoonde rondje.
  double rand,
  // Welk deel van de buitenste strook van de cd een kleur heeft die erbuiten ook veel voorkomt.
  double gelijk,
});

/// Een ring: `p[0]` de straal, `p[1]`/`p[2]` hoe ver het midden ernaast zat, `p[3]`/`p[4]` hoe ovaal hij is.
/// [dekking] is het deel van de ring waar het beeld verspringt, [kracht] hoe hard, [inBeeld] hoeveel ervan op de foto staat.
typedef _Ring = ({List<double> p, double dekking, double kracht, double inBeeld});

const _hoeken = 120;
final _cos = [for (var i = 0; i < _hoeken; i++) math.cos(i * 2 * math.pi / _hoeken)];
final _sin = [for (var i = 0; i < _hoeken; i++) math.sin(i * 2 * math.pi / _hoeken)];
final _cos2 = [for (var i = 0; i < _hoeken; i++) math.cos(i * 4 * math.pi / _hoeken)];
final _sin2 = [for (var i = 0; i < _hoeken; i++) math.sin(i * 4 * math.pi / _hoeken)];

double _straalOp(List<double> p, int i) =>
    p[0] + p[1] * _cos[i] + p[2] * _sin[i] + (p.length > 3 ? p[3] * _cos2[i] + p[4] * _sin2[i] : 0);

_Gevonden? _vanuit(_Beeld b, double cx, double cy, bool ruim) {
  final s = _Stralen(b, cx, cy, (.72 * math.max(b.w, b.h)).toInt()), m = math.min(b.w, b.h).toDouble();
  final ringen = [
    for (final r in s.ringen(.26 * m, .60 * m, .62 * math.max(b.w, b.h)))
      if (r.dekking >= .9 &&
          r.kracht >= 14 &&
          // Raakt de cd alle vier de kanten van de foto, dan valt de rand daar net buiten beeld.
          r.inBeeld >= (ruim && r.dekking >= .97 && r.kracht >= 50 && r.p[0] <= .51 * m ? .7 : .8) &&
          r.p[0] >= .30 * m &&
          _lang(r.p[1], r.p[2]) < .06 * r.p[0] &&
          _lang(r.p[3], r.p[4]) < .035 * r.p[0])
        r,
  ];
  if (ringen.isEmpty) return null;
  final rand = _zonderPlastic(s, ringen, _buitenrand(s, ringen)), p = rand.p, straal = p[0];

  double gewicht(_Ring r) => r.dekking * math.min(r.kracht, 80);
  // Het gat, vanuit zijn eigen midden. Een paar keer verplaatsen: wie er een paar punten naast kijkt, ziet twee ringen dicht bij
  // elkaar als één ring ertussenin.
  var gx = cx, gy = cy;
  var naven = const <_Ring>[];
  for (var keer = 0; keer < 3; keer++) {
    // Is de naaf wit op een wit deksel, dan is pas te zien waar de spiegel begint: tot 46 van de 120 mm.
    for (final (van, tot) in [(.07, .30), if (ruim) (.30, .39)]) {
      naven = [
        for (final r in _Stralen(b, gx, gy, ((tot + .06) * straal).toInt()).naven(van * straal, tot * straal))
          if (r.dekking >= .85 && r.kracht >= 12) r,
      ];
      if (naven.isNotEmpty) break;
    }
    if (naven.isEmpty) break;
    final som = naven.fold(0.0, (a, r) => a + gewicht(r)), beste = naven.reduce((a, r) => gewicht(r) > gewicht(a) ? r : a);
    final nu = (gx, gy);
    gx += keer < 2 ? beste.p[1] : naven.fold(0.0, (a, r) => a + gewicht(r) * r.p[1]) / som;
    gy += keer < 2 ? beste.p[2] : naven.fold(0.0, (a, r) => a + gewicht(r) * r.p[2]) / som;
    if (_lang(gx - cx - p[1], gy - cy - p[2]) > .08 * straal) {
      (gx, gy) = nu;
      break;
    }
  }

  var breed = -1.0;
  for (var i = 0; i < _hoeken; i++) {
    final r = _straalOp(p, i);
    breed = math.max(breed, 1 - _lang(cx - (b.w / 2 - .5) + r * _cos[i], cy - (b.h / 2 - .5) + r * _sin[i]) / (.5 * m));
  }
  final binnen = s.zone((i, r) => r >= .84 * _straalOp(p, i) && r <= .97 * _straalOp(p, i));
  final buiten = s.zone((i, r) => r >= 1.04 * _straalOp(p, i) && r <= 1.16 * _straalOp(p, i));
  return (
    score: gewicht(rand) + naven.fold(0.0, (a, r) => math.max(a, gewicht(r))),
    mx: cx + p[1],
    my: cy + p[2],
    straal: straal,
    e: p[3],
    f: p[4],
    gx: gx,
    gy: gy,
    gat: _gat(b, s, p, naven, gx, gy),
    scheef: naven.isEmpty ? 9 : _lang(gx - cx - p[1], gy - cy - p[2]) / straal,
    rand: breed,
    gelijk: binnen.isEmpty || buiten.length < 50 ? 0 : _Kleuren(buiten).deel(binnen),
  );
}

/// De buitenste ring, tenzij wat daarbinnen ligt nog bij de ondergrond hoort: het doosje heeft zelf ook ronde randen.
_Ring _buitenrand(_Stralen s, List<_Ring> ringen) {
  final buiten = s.zone((i, r) => r >= 1.01 * _straalOp(ringen.last.p, i) + 1.2);
  if (buiten.length < 80) return ringen.last;
  final ondergrond = _Kleuren(buiten);
  var k = ringen.length - 1;
  while (k > 0 && ringen[k - 1].p[0] >= .9 * ringen.last.p[0]) {
    final zone = s.zone((i, r) => r >= _straalOp(ringen[k - 1].p, i) + 1.2 && r <= _straalOp(ringen[k].p, i) - 1.2);
    // Te smal om iets over te zeggen: dan is het de schaduw of het randje van de ring ernaast.
    if (zone.length >= 30 && ondergrond.deel(zone) < .6) break;
    k--;
  }
  return ringen[k];
}

/// Buiten de druk is een cd nog een paar millimeter doorzichtig. Schijnt daar een GEKLEURDE ondergrond doorheen, dan houdt de cd
/// op waar de druk ophoudt: bij Gipsy Kings draaide er anders een oranje boogje mee.
_Ring _zonderPlastic(_Stralen s, List<_Ring> ringen, _Ring rand) {
  final straal = rand.p[0], grond = _midden(s.zone((i, r) => r >= _straalOp(rand.p, i) + 2));
  if (grond == null || _bont(grond) < 35) return rand;
  double erdoor(List<int> zone) => zone.isEmpty ? 0 : zone.where((k) => _zelfdeTint(_kleur(k), grond)).length / zone.length;
  // De buitenste ring waar vlak binnen niets van de tafel te zien is: daar houdt de druk op.
  for (final r in ringen.reversed) {
    final d = r.p[0] / straal;
    if (d >= .99 || d < .94) continue;
    if (erdoor(s.zone((i, q) => q <= _straalOp(r.p, i) - 1.2 && q >= _straalOp(r.p, i) - 4.2)) > .02) continue;
    return erdoor(s.zone((i, q) => q >= _straalOp(r.p, i) + 1.2 && q <= _straalOp(rand.p, i) - 1.5)) >= .15 ? r : rand;
  }
  return rand;
}

/// Het gat, ruimer als een GEKLEURDE ondergrond door de doorzichtige naaf schijnt: dan loopt het tot waar de druk begint.
/// Een wit deksel of zwart doek door de naaf heen ziet eruit als een naaf, en blijft.
double _gat(_Beeld b, _Stralen s, List<double> p, List<_Ring> naven, double gx, double gy) {
  final straal = p[0];
  _Ring? druk;
  for (final r in naven) {
    final d = r.p[0] / straal;
    if (d < .135 || d > .25 || r.dekking < .9 || r.kracht < 50) continue;
    if (druk == null || r.dekking * math.min(r.kracht, 200) > druk.dekking * math.min(druk.kracht, 200)) druk = r;
  }
  if (druk == null) return _kGat;
  final d = druk.p[0] / straal, rond = _Stralen(b, gx, gy, (.38 * straal).toInt());
  _Kleur? tussen(double van, double tot) => _midden(rond.zone((i, r) => r >= van * straal && r < tot * straal));
  final gat = tussen(0, .11), ring = tussen(.13, math.max(.14, d - .012)), cd = tussen(d + .03, d + .12);
  final ondergrond = _midden(s.zone((i, r) => r >= _straalOp(p, i) + 2));
  if (gat == null || ring == null || cd == null || ondergrond == null) return _kGat;
  if (_bont(gat) < 35 || _bont(ondergrond) < 35) return _kGat;
  if (_verschil(ring, gat) >= _verschil(ring, cd)) return _kGat;
  // Ruim erbuiten: schuin gefotografeerd is een naaf ovaal, en één streepje tafel valt op.
  return _tintVerschil(gat, ondergrond) < 40 ? d * 1.11 : _kGat;
}

typedef _Kleur = (double, double, double);

double _lang(double x, double y) => math.sqrt(x * x + y * y);

double _bont(_Kleur k) => math.max(k.$1, math.max(k.$2, k.$3)) - math.min(k.$1, math.min(k.$2, k.$3));

double _tint(_Kleur k) => math.atan2(math.sqrt(3) * (k.$2 - k.$3), 2 * k.$1 - k.$2 - k.$3) * 180 / math.pi;

double _tintVerschil(_Kleur a, _Kleur b) => ((_tint(a) - _tint(b) + 540) % 360 - 180).abs();

/// Is [a] duidelijk gekleurd, en in de tint van [b]?
bool _zelfdeTint(_Kleur a, _Kleur b) => _bont(a) >= 30 && _tintVerschil(a, b) < 40;

_Kleur _kleur(int k) => (((k >> 16) & 255).toDouble(), ((k >> 8) & 255).toDouble(), (k & 255).toDouble());

double _verschil(_Kleur? a, _Kleur? b) => a == null || b == null
    ? 999
    : math.max((a.$1 - b.$1).abs(), math.max((a.$2 - b.$2).abs(), (a.$3 - b.$3).abs()));

/// De middelste kleur van een zone, per kanaal; null als er te weinig van in beeld is.
_Kleur? _midden(List<int> zone) => zone.length < 50 ? null : _middelste(zone);

_Kleur _middelste(List<int> zone) {
  double kanaal(int schuif) => (([for (final k in zone) (k >> schuif) & 255]..sort())[zone.length ~/ 2]).toDouble();
  return (kanaal(16), kanaal(8), kanaal(0));
}

double _mediaan(List<double> l) => l.isEmpty ? 0 : (l..sort())[l.length ~/ 2];

/// Welke kleuren er in een zone zitten, in vakken van 32, gladgestreken over de buren.
class _Kleuren {
  final _vak = Float64List(1000);

  _Kleuren(List<int> zone) {
    for (final k in zone) {
      final r = (k >> 21) & 7, g = (k >> 13) & 7, b = (k >> 5) & 7;
      for (var i = -1; i <= 1; i++) {
        for (var j = -1; j <= 1; j++) {
          for (var l = -1; l <= 1; l++) {
            _vak[(r + i + 1) * 100 + (g + j + 1) * 10 + b + l + 1] += 1 / (1 << (i.abs() + j.abs() + l.abs())) / zone.length;
          }
        }
      }
    }
  }

  /// Het deel van [zone] met een kleur die hier veel voorkomt.
  double deel(List<int> zone) =>
      zone.where((k) => _vak[(((k >> 21) & 7) + 1) * 100 + (((k >> 13) & 7) + 1) * 10 + ((k >> 5) & 7) + 1] > .08).length /
      zone.length;
}

/// De foto op hoogstens 320 punten, licht verzacht.
class _Beeld {
  final int w, h;
  final Float32List k;

  _Beeld._(this.w, this.h, this.k);

  factory _Beeld(img.Image im) {
    final w = im.width, h = im.height, b = im.getBytes(order: img.ChannelOrder.rgb), k = Float32List(w * h * 3);
    for (var y = 0; y < h; y++) {
      final boven = math.max(0, y - 1) * w, hier = y * w, onder = math.min(h - 1, y + 1) * w;
      for (var x = 0; x < w; x++) {
        final l = math.max(0, x - 1), r = math.min(w - 1, x + 1);
        for (var c = 0; c < 3; c++) {
          k[(hier + x) * 3 + c] = (b[(boven + x) * 3 + c] +
                  b[(onder + x) * 3 + c] +
                  b[(hier + l) * 3 + c] +
                  b[(hier + r) * 3 + c] +
                  4 * b[(hier + x) * 3 + c]) /
              8;
        }
      }
    }
    return _Beeld._(w, h, k);
  }

  /// Het midden waar de randen naar wijzen: bij een ring staat elke kleurovergang dwars op de straal.
  (double, double) midden() {
    final m = math.min(w, h).toDouble(), xs = <double>[], ys = <double>[], ux = <double>[], uy = <double>[], g = <double>[];
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        if (_lang(x - w / 2, y - h / 2) <= .12 * m) continue;
        var dx = 0.0, dy = 0.0, meest = 0.0;
        final p = (y * w + x) * 3;
        for (var c = 0; c < 3; c++) {
          final a = k[p + 3 + c] - k[p - 3 + c], b = k[p + w * 3 + c] - k[p - w * 3 + c];
          if (a.abs() + b.abs() > meest) (meest, dx, dy) = (a.abs() + b.abs(), a, b);
        }
        final l = _lang(dx, dy);
        if (l <= 24) continue;
        xs.add(x.toDouble());
        ys.add(y.toDouble());
        ux.add(dx / l);
        uy.add(dy / l);
        g.add(math.min(l, 60));
      }
    }
    if (xs.length < 60) return (w / 2 - .5, h / 2 - .5);
    final stap = math.max(1, xs.length / 6000);
    (double, double) ronde(double cx, double cy, double half, double per, double breed) {
      var beste = -1.0, bx = cx, by = cy;
      final n = (2 * half / per + 1e-6).floor();
      for (var j = 0; j <= n; j++) {
        for (var i = 0; i <= n; i++) {
          final x = cx - half + i * per, y = cy - half + j * per;
          var v = 0.0;
          for (var q = 0.0; q < xs.length; q += stap) {
            final z = q.toInt(), d = ((x - xs[z]) * uy[z] - (y - ys[z]) * ux[z]) / breed;
            if (d.abs() < 3) v += math.exp(-d * d) * g[z];
          }
          if (v > beste) (beste, bx, by) = (v, x, y);
        }
      }
      return (bx, by);
    }

    var (x, y) = ronde(w / 2 - .5, h / 2 - .5, .16 * m, .016 * m, 3);
    (x, y) = ronde(x, y, 5, 1.25, 1.5);
    return ronde(x, y, 1.5, .5, 1);
  }
}

/// Het beeld rond één midden: per straal en per hoek een kleur.
class _Stralen {
  final int n;
  final Uint8List v;
  final Uint8List inBeeld;

  _Stralen._(this.n, this.v, this.inBeeld);

  factory _Stralen(_Beeld b, double cx, double cy, int n) {
    final v = Uint8List(n * _hoeken * 3), binnen = Uint8List(n * _hoeken);
    for (var r = 0; r < n; r++) {
      for (var i = 0; i < _hoeken; i++) {
        final x = cx + r * _cos[i], y = cy + r * _sin[i], p = r * _hoeken + i;
        if (x >= 0 && y >= 0 && x <= b.w - 1 && y <= b.h - 1) binnen[p] = 1;
        final bx = x.clamp(0.0, b.w - 1.001), by = y.clamp(0.0, b.h - 1.001), x0 = bx.toInt(), y0 = by.toInt();
        final fx = bx - x0, fy = by - y0, q = (y0 * b.w + x0) * 3, o = q + b.w * 3;
        for (var c = 0; c < 3; c++) {
          final boven = b.k[q + c] * (1 - fx) + b.k[q + 3 + c] * fx, onder = b.k[o + c] * (1 - fx) + b.k[o + 3 + c] * fx;
          v[p * 3 + c] = (boven * (1 - fy) + onder * fy).toInt();
        }
      }
    }
    return _Stralen._(n, v, binnen);
  }

  /// De kleuren waar [waar] (hoek, straal) ja op zegt, als 0xRRGGBB. Alleen wat op de foto staat.
  List<int> zone(bool Function(int i, int r) waar) => [
        for (var r = 0; r < n; r++)
          for (var i = 0; i < _hoeken; i++)
            if (inBeeld[r * _hoeken + i] == 1 && waar(i, r)) _op(r, i),
      ];

  int _op(int r, int i) {
    final p = (r * _hoeken + i) * 3;
    return v[p] << 16 | v[p + 1] << 8 | v[p + 2];
  }

  double _sprong(int r1, int r2, int i) {
    var meest = 0;
    for (var c = 0; c < 3; c++) {
      meest = math.max(meest, (v[(r1 * _hoeken + i) * 3 + c] - v[(r2 * _hoeken + i) * 3 + c]).abs());
    }
    return meest.toDouble();
  }

  /// Hoe hard het beeld verspringt, per straal en hoek. [breed]: ook over twee punten, voor een zachte rand.
  Float32List _sprongen(int tot, {required bool breed}) {
    final e = Float32List(tot * _hoeken), rand = breed ? 2 : 1;
    for (var r = rand; r < tot - rand; r++) {
      for (var i = 0; i < _hoeken; i++) {
        if (inBeeld[(r + rand) * _hoeken + i] == 0) continue;
        e[r * _hoeken + i] =
            breed ? (_sprong(r + 1, r - 1, i) + _sprong(r + 2, r - 2, i)) * .5 : _sprong(r + 1, r - 1, i);
      }
    }
    return e;
  }

  /// Alle ringen met een straal tussen [van] en [tot], van klein naar groot.
  List<_Ring> ringen(double van, double tot, double einde) =>
      _zoek(van.toInt(), math.min(tot, einde.toInt() - 8).toInt(), 3, _sprongen(einde.toInt(), breed: true), 12, 5, 5);

  /// De ringen rond het gat.
  List<_Ring> naven(double van, double tot) =>
      _zoek(math.max(6, van.toInt()), tot.toInt() + 1, 2, _sprongen(n, breed: false), 10, 4, 3);

  List<_Ring> _zoek(int van, int tot, int stap, Float32List e, double grens, int d, int vrij) {
    final einde = e.length ~/ _hoeken, uit = <_Ring>[];
    for (var r0 = van; r0 < tot; r0 += stap) {
      if (r0 - d < 0 || r0 + d >= einde) continue;
      // Per hoek de hardste sprong in de buurt van deze straal.
      final r = Float64List(_hoeken), w = Float64List(_hoeken), mee = List.filled(_hoeken, false);
      var aantal = 0, binnen = 0;
      for (var i = 0; i < _hoeken; i++) {
        var beste = -1.0;
        for (var q = r0 - d; q <= r0 + d; q++) {
          if (e[q * _hoeken + i] <= beste) continue;
          beste = e[q * _hoeken + i];
          r[i] = q.toDouble();
        }
        // En daarbinnen het zwaartepunt: een zachte rand is een paar punten breed.
        var som = 0.0, plek = 0.0;
        final top = r[i].toInt();
        for (var q = math.max(0, top - 2); q <= math.min(einde - 1, top + 3); q++) {
          final k = e[q * _hoeken + i] * e[q * _hoeken + i];
          som += k;
          plek += k * q;
        }
        if (som > 0) r[i] = plek / som;
        if (inBeeld[r0 * _hoeken + i] == 1) binnen++;
        mee[i] = beste > grens && (vrij == 3 || inBeeld[(r0 + d) * _hoeken + i] == 1);
        if (mee[i]) aantal++;
        w[i] = mee[i] ? 1 : 0;
      }
      if (aantal < .5 * _hoeken || (vrij == 5 && binnen < .55 * _hoeken)) continue;
      // Een ring erdoor; wat er ver naast ligt (een letter, een kras) telt steeds minder.
      var p = const <double>[];
      for (var keer = 0; keer < 8; keer++) {
        p = _pas(r, w, vrij);
        for (var i = 0; i < _hoeken; i++) {
          final mis = r[i] - _straalOp(p, i);
          w[i] = mee[i] ? 1 / (1 + mis * mis) : 0;
        }
      }
      var geteld = 0, raak = 0;
      final kracht = <double>[];
      for (var i = 0; i < _hoeken; i++) {
        final f = _straalOp(p, i).round();
        if (vrij == 5 && inBeeld[(f + 2).clamp(0, einde - 1) * _hoeken + i] == 0) continue;
        geteld++;
        var k = 0.0;
        for (var q = -1; q <= 1; q++) {
          k = math.max(k, e[(f + q).clamp(0, einde - 1) * _hoeken + i]);
        }
        if (k > grens) raak++;
        kracht.add(k);
      }
      if (geteld < .5 * _hoeken) continue;
      uit.add((p: p, dekking: raak / geteld, kracht: _mediaan(kracht), inBeeld: geteld / _hoeken));
    }
    uit.sort((a, b) => a.p[0].compareTo(b.p[0]));
    // Dezelfde ring komt van verschillende kanten binnen: de best gepaste blijft.
    double hoeGoed(_Ring r) => r.dekking * math.min(r.kracht, 60);
    final los = <_Ring>[];
    for (final r in uit) {
      if (los.isEmpty || (r.p[0] - los.last.p[0]).abs() >= 1.2) {
        los.add(r);
      } else if (hoeGoed(r) > hoeGoed(los.last)) {
        los.last = r;
      }
    }
    return los;
  }
}

/// De ring die het best door [r] loopt met gewichten [w]: kleinste kwadraten, met [vrij] onbekenden.
List<double> _pas(Float64List r, Float64List w, int vrij) {
  final a = List.generate(vrij, (_) => Float64List(vrij + 1));
  final b = Float64List(5);
  for (var i = 0; i < _hoeken; i++) {
    if (w[i] == 0) continue;
    b
      ..[0] = 1
      ..[1] = _cos[i]
      ..[2] = _sin[i]
      ..[3] = _cos2[i]
      ..[4] = _sin2[i];
    for (var j = 0; j < vrij; j++) {
      for (var k = 0; k < vrij; k++) {
        a[j][k] += w[i] * b[j] * b[k];
      }
      a[j][vrij] += w[i] * b[j] * r[i];
    }
  }
  // Een klein tegenwicht: met een halve ring in beeld mag hij niet wegdrijven.
  for (var j = 1; j < vrij; j++) {
    a[j][j] += j > 2 ? .03 : .001;
  }
  for (var j = 0; j < vrij; j++) {
    var top = j;
    for (var k = j + 1; k < vrij; k++) {
      if (a[k][j].abs() > a[top][j].abs()) top = k;
    }
    final rij = a[top];
    a[top] = a[j];
    a[j] = rij;
    for (var k = 0; k < vrij; k++) {
      if (k == j) continue;
      final f = a[k][j] / rij[j];
      for (var q = j; q <= vrij; q++) {
        a[k][q] -= f * rij[q];
      }
    }
  }
  return [for (var j = 0; j < vrij; j++) a[j][vrij] / a[j][j]];
}
