/// De draaitafelproef: is een "vinyl" echt van een plaat gespeeld?
///
/// Een plaat ligt nooit perfect in het midden. Daardoor golft het tempo één keer per omwenteling een klein beetje, bij
/// elke plaat en elke draaitafel: 0,5556 keer per seconde op 33 toeren, 0,75 keer op 45. Naast een digitale kopie van
/// dezelfde opname (je cd) is die golf te meten, tot op enkele miljoensten van een seconde. Een digitale kopie loopt overal
/// gelijk met je cd, of drijft kaarsrecht weg.
///
/// **Waarom (Saber, 26-12-2026, bij Britney Spears "In the Zone", vinyl 16/48).** *"wil je eens nagaan of al de liedjes
/// echte vinyl kwaliteit zijn aan 16/48 … wees streng in je controle en eerlijk! want er komen er nu veel binnen"*. Van
/// 81 "vinyls" in 16 bit bleken er 13 een cd of een stream (Shania Twain, Eminem, Dua Lipa …). De app nam ze aan omdat
/// het bij hen nergens stil werd ([kGroefruis], vinylspoor.dart) — maar een nummer kan ook op cd nergens stil worden.
///
/// Zo gemeten: eerst grof uitlijnen op de aanslagen (een plaat draait tot 1,2 % te snel of te traag), dan de kandidaat op
/// de snelheid van de cd brengen, en dan tien keer per seconde hoeveel hij voor of achter loopt. Uit die lijn gaat de
/// trage beweging weg (± 4 s), en in wat overblijft wordt de golf gezocht.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'fft.dart';

/// Wat de proef zegt: van een plaat, digitaal, of gemeten zonder dat het een van beide bewijst.
enum Draaisoort { plaat, digitaal, geenDraai }

/// De uitslag: [toeren] (33, 45, of 0), de golf in µs ([golfUs]) en hoeveel keer hij boven de rest uitkomt ([maal]), hoe
/// hard de lijn verder trilt ([trilUs]), hoeveel miljoensten de kandidaat sneller of trager loopt ([ppm]), en hoeveel
/// seconden er gemeten zijn.
typedef Draai = ({
  Draaisoort soort,
  int toeren,
  double golfUs,
  double maal,
  double trilUs,
  double ppm,
  double seconden,
});

/// Op deze frequentie, mono, komen beide kopieën binnen.
const int kDraaiHz = 44100;

/// Zoveel keer moet de golf boven de rest van de lijn uitkomen, en zoveel µs moet hij zijn. Gemeten 26-12-2026 op 717
/// platen: 15 tot ruim 2000 µs, op één na boven 19. Lager is geen plaat maar de muziek zelf: een maat op 133 slagen per
/// minuut duurt net zo lang als één omwenteling, en een andere klank schuift dan elke maat een paar µs mee (Ace of Base
/// "Beautiful Life": 6 µs, en digitaal stil).
const double kDraaiMaal = 8;
const double kDraaiUs = 12;

/// Zover (in Hz) rond het toerental wordt de golf gezocht; bij een golf over twee omwentelingen de helft. In de tijd van je
/// cd ligt hij vast, ook als de draaitafel te snel of te traag loopt: één omwenteling is altijd evenveel muziek. Van 742
/// platen lagen er 27 meer dan 0,002 Hz ernaast, en vijf rond 0,005 (50 Cent "Candy Shop").
///
/// **Smal, en niet de sterkste golf uit de buurt.** Een snaar om het plateau is iets langer dan het plateau, en golft
/// dus iets trager: bij negen nummers van Michael Jackson en Lady Gaga op 0,54, sterker dan de plaat zelf op 0,5556. Wie
/// alleen naar de sterkste keek, vond de plaat niet (26-12-2026).
const double kDraaiNaast = 0.007;

/// Is de rest van de lijn onrustiger dan dit (µs), dan zou de golf van een gewone plaat erin wegvallen (99 % van de platen
/// golft meer dan 33 µs, en ×[kDraaiMaal] is nodig). Dan is geen golf geen nee, maar niet te meten.
const double kDraaiOnrust = 4;

/// De golf van een plaat loopt het hele nummer door in de pas: tussen de twee helften mag hij zoveel graden verschuiven.
const double kDraaiFase = 60;

/// Trilt de lijn minder dan dit, zonder golf, dan is de kandidaat digitaal — ook als hij kaarsrecht wegdrijft (Nicoletta
/// "Mamy Blue": 653 ppm sneller en 20 µs).
const double kDraaiStil = 25;

/// [d] in woorden, voor het logboek en als reden bij het bewijs (`soortBewijs`).
String draaiZin(Draai d) => switch (d.soort) {
      Draaisoort.plaat => 'van een plaat op ${d.toeren} toeren: een golf van ${d.golfUs.round()} µs',
      Draaisoort.digitaal => d.ppm.abs() <= 10
          ? 'geen plaat: hij loopt gelijk met je cd, zonder de golf van een draaitafel'
          : 'geen plaat: hij loopt kaarsrecht van je cd weg, zonder de golf van een draaitafel',
      Draaisoort.geenDraai => 'geen golf van een draaitafel gevonden naast je cd',
    };

/// Frequentie van een golf per omwenteling.
const double _f33 = 100 / 180, _f45 = 0.75;

final Map<int, Float64List> _vensters = {};
Float64List _hann(int n) => _vensters.putIfAbsent(
    n, () => Float64List.fromList([for (var i = 0; i < n; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / n)]));

/// Hoeveel samples [b] vanaf [bVan] later loopt dan [a] vanaf [aVan], binnen ±[rand], en hoe scherp dat antwoord is (de
/// piek tegen het gemiddelde). Alleen de fase telt, tussen [f0] en [f1] Hz: een andere klank of sterkte maakt niets uit.
({double lag, double scherp}) _verschil(
    Float32List a, int aVan, Float32List b, int bVan, int n, int rand, double f0, double f1) {
  final w = _hann(n), re = Float64List(n), im = Float64List(n);
  for (var i = 0; i < n; i++) {
    final x = aVan + i, y = bVan + i;
    if (x >= 0 && x < a.length) re[i] = a[x] * w[i];
    if (y >= 0 && y < b.length) im[i] = b[y] * w[i];
  }
  // Twee reële signalen in één FFT; dan alleen de fase van hun kruisspectrum.
  fft(re, im);
  final cr = Float64List(n), ci = Float64List(n);
  final k1 = math.min((f1 * n / kDraaiHz).round(), n ~/ 2 - 1);
  for (var k = math.max(1, (f0 * n / kDraaiHz).round()); k <= k1; k++) {
    final m = n - k;
    final ar = (re[k] + re[m]) / 2, ai = (im[k] - im[m]) / 2, br = (im[k] + im[m]) / 2, bi = (re[m] - re[k]) / 2;
    final x = br * ar + bi * ai, y = bi * ar - br * ai, g = math.sqrt(x * x + y * y);
    if (g == 0) continue;
    cr[k] = x / g;
    ci[k] = y / g;
    cr[m] = x / g;
    ci[m] = -y / g;
  }
  fft(ci, cr); // De terugweg: met de delen verwisseld is dit de inverse.
  double op(int l) => cr[(l + n) % n];
  var top = 0.0, waar = 0, som = 0.0;
  for (var l = -rand; l <= rand; l++) {
    final v = op(l).abs();
    som += v;
    if (v > top) {
      top = v;
      waar = l;
    }
  }
  if (top == 0) return (lag: 0, scherp: 0);
  final d = _tussen(op(waar - 1), op(waar), op(waar + 1));
  return (lag: waar + d, scherp: top / (som / (2 * rand + 1)));
}

/// Waar de top tussen drie punten ligt (een parabool), van -1 tot 1 naast het middelste.
double _tussen(double links, double midden, double rechts) {
  final d = (links - rechts) / (2 * (links - 2 * midden + rechts));
  return d.isFinite && d.abs() < 1 ? d : 0;
}

double _mediaan(Iterable<double> x) {
  final y = x.toList()..sort();
  return y.isEmpty ? 0 : y[y.length ~/ 2];
}

const int _sprong = 512, _banden = 8;

/// De aanslagen van [x]: per 512 samples hoeveel elk van acht banden harder wordt, elke band op gemiddelde 0 en
/// spreiding 1.
Float32List _aanslagen(Float32List x) {
  const n = 1024, rand = [3, 6, 10, 16, 26, 42, 68, 110, 180];
  final w = _hann(n), aantal = math.max(0, (x.length - n) ~/ _sprong);
  final uit = Float32List(aantal * _banden), vorig = Float64List(_banden);
  final re = Float64List(n), im = Float64List(n);
  for (var i = 0; i < aantal; i++) {
    for (var j = 0; j < n; j++) {
      re[j] = x[i * _sprong + j] * w[j];
      im[j] = 0;
    }
    fft(re, im);
    for (var q = 0; q < _banden; q++) {
      var e = 1e-6;
      for (var k = rand[q]; k < rand[q + 1]; k++) {
        e += re[k] * re[k] + im[k] * im[k];
      }
      final l = math.log(e);
      if (i > 0) uit[i * _banden + q] = math.max(0, l - vorig[q]);
      vorig[q] = l;
    }
  }
  for (var q = 0; q < _banden; q++) {
    var gem = 0.0, kwadraat = 0.0;
    for (var i = q; i < uit.length; i += _banden) {
      gem += uit[i];
    }
    gem /= math.max(1, aantal);
    for (var i = q; i < uit.length; i += _banden) {
      uit[i] -= gem;
      kwadraat += uit[i] * uit[i];
    }
    final s = math.sqrt(kwadraat / math.max(1, aantal));
    if (s == 0) continue;
    for (var i = q; i < uit.length; i += _banden) {
      uit[i] /= s;
    }
  }
  return uit;
}

/// De rechte lijn door [p]: `y = plaats + helling · x`.
({double plaats, double helling}) _lijn(List<(double, double)> p) {
  var mx = 0.0, my = 0.0, sxy = 0.0, sxx = 0.0;
  for (final (x, y) in p) {
    mx += x / p.length;
    my += y / p.length;
  }
  for (final (x, y) in p) {
    sxy += (x - mx) * (y - my);
    sxx += (x - mx) * (x - mx);
  }
  final h = sxx == 0 ? 0.0 : sxy / sxx;
  return (plaats: my - h * mx, helling: h);
}

/// Waar de kandidaat ligt en hoe snel hij loopt, op de aanslagen. Eerst alsof hij even snel loopt, en vindt dat niets,
/// dan alsof hij 0,4 of 0,8 % afwijkt: over een stuk van 20 s schuift zo'n plaat al een tiende seconde, en dan vallen de
/// aanslagen niet meer op elkaar. Null: het is niet dezelfde opname, of er zijn te weinig stukken.
({double plaats, double helling})? _grof(Float32List a, Float32List b) {
  final ea = _aanslagen(a), eb = _aanslagen(b);
  for (final rek in const [0.0, 0.004, -0.004, 0.008, -0.008]) {
    final lijn = _grofOp(ea, eb, rek);
    if (lijn != null) return lijn;
  }
  return null;
}

/// [_grof], met de kandidaat [rek] uitgerekt: veertien stukken van 20 s, elk ±25 s gezocht, en de rechte lijn waar de
/// meeste op liggen.
({double plaats, double helling})? _grofOp(Float32List ea, Float32List eb, double rek) {
  final na = ea.length ~/ _banden, nb = eb.length ~/ _banden;
  const stuk = 20 * kDraaiHz ~/ _sprong, zoek = 25 * kDraaiHz ~/ _sprong, stukken = 14;
  if (na <= stuk) return null;
  // Per tel van het stuk hoeveel verder de uitgerekte kandidaat is, vanaf het midden.
  final verder = Int32List.fromList([for (var j = 0; j < stuk; j++) ((j - stuk / 2) * rek).round()]);
  final punten = <(double, double)>[];
  for (var i = 0; i < stukken; i++) {
    final s = (na - stuk) * i ~/ (stukken - 1);
    final cc = Float64List(2 * zoek + 3);
    var top = 0.0, waar = 0;
    for (var l = -zoek; l <= zoek; l++) {
      final o = s + l;
      if (o + verder.first < 0 || o + stuk + verder.last > nb || o < 0 || o + stuk > nb) continue;
      var q = 0.0;
      for (var j = 0; j < stuk; j++) {
        final a0 = (s + j) * _banden, b0 = (o + j + verder[j]) * _banden;
        for (var k = 0; k < _banden; k++) {
          q += ea[a0 + k] * eb[b0 + k];
        }
      }
      cc[l + zoek + 1] = q;
      if (q > top) {
        top = q;
        waar = l;
      }
    }
    if (top / (stuk * _banden) <= 0.12) continue;
    final d = _tussen(cc[waar + zoek], cc[waar + zoek + 1], cc[waar + zoek + 2]);
    punten.add(((s + stuk / 2) * _sprong, (waar + d) * _sprong));
  }
  if (punten.length < 3) return null;
  var beste = 2.5;
  List<(double, double)>? op;
  for (final p in punten) {
    for (final q in punten) {
      if (q.$1 - p.$1 < 20 * kDraaiHz) continue;
      final h = (q.$2 - p.$2) / (q.$1 - p.$1);
      if (h.abs() > 0.012) continue;
      final mee = [for (final x in punten) if ((x.$2 - p.$2 - h * (x.$1 - p.$1)).abs() < 400) x];
      final score = mee.length - h.abs() * 10;
      if (score > beste) {
        beste = score;
        op = mee;
      }
    }
  }
  return op == null ? null : _lijn(op);
}

/// [b] op de plaats en de snelheid van de cd ([lijn]), zo lang als [n] samples (kubisch ertussen).
Float32List _opSnelheid(Float32List b, ({double plaats, double helling}) lijn, int n) {
  final uit = Float32List(n);
  for (var i = 0; i < n; i++) {
    final x = i + lijn.plaats + lijn.helling * i, k = x.floor();
    if (k < 1 || k + 2 >= b.length) continue;
    final t = x - k, p0 = b[k - 1], p1 = b[k], p2 = b[k + 1], p3 = b[k + 2];
    uit[i] = p1 + 0.5 * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)));
  }
  return uit;
}

/// De draaitafelproef op [kandidaat], naast [digitaal] (je cd): allebei mono op [kDraaiHz]. Null als het niet te meten
/// is — een andere opname of mix, te weinig muziek, of een te onrustige lijn ([kDraaiOnrust]). Rekent seconden lang: buiten een toets op een eigen draad.
Draai? meetDraai(Float32List digitaal, Float32List kandidaat) {
  final eerste = _grof(digitaal, kandidaat);
  if (eerste == null) return null;
  var grof = eerste;
  var b = _opSnelheid(kandidaat, grof, digitaal.length);

  // Eerst op 3 s om de 1,5 s, ruim (±80 ms): waar moet de fijne meting kijken? Loopt die lijn nog scheef — de aanslagen
  // zeggen de snelheid maar op een paar duizendsten na — dan eerst de snelheid bijstellen.
  const breed = 131072, stapBreed = 66150;
  var ruw = <(double, double)>[];
  for (var beurt = 0;; beurt++) {
    ruw = [];
    for (var s = 0; s + breed <= digitaal.length; s += stapBreed) {
      final v = _verschil(digitaal, s, b, s, breed, 3500, 150, 4000);
      if (v.scherp > 12) ruw.add((s + breed / 2, v.lag));
    }
    final scheef = _mediaan([
      for (var i = 1; i < ruw.length; i++) (ruw[i].$2 - ruw[i - 1].$2) / (ruw[i].$1 - ruw[i - 1].$1),
    ]);
    if (beurt == 2 || scheef.abs() < 0.0002) break;
    final plaats = _mediaan([for (final (x, y) in ruw) y - scheef * x]);
    grof = (
      plaats: grof.plaats + plaats * (1 + grof.helling),
      helling: grof.helling + scheef * (1 + grof.helling),
    );
    b = _opSnelheid(kandidaat, grof, digitaal.length);
  }
  final spoor = [
    for (final x in ruw)
      if (_pastBijBuren(x, ruw)) x,
  ];
  if (spoor.length < 8) return null;

  // Dan tien keer per seconde, op 0,37 s: hoeveel samples loopt hij achter?
  const smal = 16384, stap = 4410;
  final rij = <(double, double)>[];
  var g = 0;
  for (var s = 0; s + smal < digitaal.length; s += stap) {
    final m = s + smal / 2;
    while (g + 1 < spoor.length && spoor[g + 1].$1 <= m) {
      g++;
    }
    final p = spoor[g], q = spoor[math.min(g + 1, spoor.length - 1)];
    if (math.min((m - p.$1).abs(), (m - q.$1).abs()) > 3 * kDraaiHz) continue;
    final verwacht = (q.$1 == p.$1 || m < p.$1
            ? p.$2
            : m > q.$1
                ? q.$2
                : p.$2 + (q.$2 - p.$2) * (m - p.$1) / (q.$1 - p.$1))
        .round();
    if (s + verwacht < 0) continue;
    final v = _verschil(digitaal, s, b, s + verwacht, smal, 150, 200, 8000);
    if (v.scherp < 5) continue;
    rij.add((m / kDraaiHz, verwacht + v.lag + grof.helling * m));
  }
  if (rij.length < 300) return null;
  return draaiOordeel(rij);
}

/// Ligt [x] op dezelfde lijn als minstens de helft van zijn buren binnen 8 s?
bool _pastBijBuren((double, double) x, List<(double, double)> alle) {
  final buren = [for (final y in alle) if ((y.$1 - x.$1).abs() < 8 * kDraaiHz) y];
  final mee = buren.where((y) => (y.$2 - x.$2).abs() < 60 + (y.$1 - x.$1).abs() * 0.0004).length;
  return mee >= math.max(2, buren.length / 2);
}

/// Het oordeel over [rij]: (seconde, samples achter). Null als er te weinig is, of als de lijn te onrustig is.
Draai? draaiOordeel(List<(double, double)> rij) {
  // Een gat van meer dan 5 s breekt de lijn: een knip in een van de twee.
  final stukken = <List<(double, double)>>[[]];
  for (final x in rij) {
    if (stukken.last.isNotEmpty && x.$1 - stukken.last.last.$1 > 5) stukken.add([]);
    stukken.last.add(x);
  }
  final groot = [for (final s in stukken) if (s.length >= 150) s];
  if (groot.isEmpty) return null;
  final helling = _lijn(groot.reduce((a, b) => b.length > a.length ? b : a)).helling;

  // De trage beweging eraf (± 4 s): wat overblijft in µs.
  final snel = <(double, double)>[];
  for (final stuk in groot) {
    final v = [for (final (t, y) in stuk) (t, (y - helling * t) / kDraaiHz * 1e6)];
    var a = 0, b = 0, som = 0.0;
    for (final (t, y) in v) {
      while (b < v.length && v[b].$1 <= t + 4) {
        som += v[b++].$2;
      }
      while (v[a].$1 < t - 4) {
        som -= v[a++].$2;
      }
      snel.add((t, y - som / (b - a)));
    }
  }
  final grens = 6 * _mediaan([for (final x in snel) x.$2.abs()]) + 5;
  final z = [for (final x in snel) if (x.$2.abs() < grens) x];
  if (z.isEmpty) return null;

  ({double hoog, double fase}) golf(double f, Iterable<(double, double)> q) {
    var c = 0.0, s = 0.0, n = 0;
    for (final (t, y) in q) {
      c += y * math.cos(2 * math.pi * f * t);
      s += y * math.sin(2 * math.pi * f * t);
      n++;
    }
    return n == 0 ? (hoog: 0, fase: 0) : (hoog: 2 * math.sqrt(c * c + s * s) / n, fase: math.atan2(s, c));
  }

  final rest = _mediaan([for (var f = 0.25; f <= 1.6; f += 0.004) golf(f, z).hoog]);
  final midden = _mediaan([for (final x in z) x.$1]);
  final tril = math.sqrt(z.fold<double>(0, (s, x) => s + x.$2 * x.$2) / z.length);
  final ppm = helling / kDraaiHz * 1e6, seconden = rij.length * 4410 / kDraaiHz;
  Draai uit(Draaisoort soort, int toeren, double hoog) => (
        soort: soort,
        toeren: toeren,
        golfUs: hoog,
        maal: rest == 0 ? 0 : hoog / rest,
        trilUs: tril,
        ppm: ppm,
        seconden: seconden,
      );

  var hoogste = 0.0;
  // Eén golf per omwenteling, of een over twee: sommige draaitafels wiebelen zo (Toto "Rosanna": 105 µs).
  for (final (f0, toeren, naast) in [
    (_f33, 33, kDraaiNaast),
    (_f45, 45, kDraaiNaast),
    (_f33 / 2, 33, kDraaiNaast / 2),
    (_f45 / 2, 45, kDraaiNaast / 2),
  ]) {
    var beste = 0.0, op = f0;
    for (var f = f0 - naast; f <= f0 + naast; f += 0.0003) {
      final h = golf(f, z).hoog;
      if (h > beste) {
        beste = h;
        op = f;
      }
    }
    hoogste = math.max(hoogste, beste);
    if (beste <= kDraaiUs || beste < kDraaiMaal * rest) continue;
    // Op de rand is het de flank van een golf die ernaast ligt, geen top.
    if ((op - f0).abs() > naast - 0.00045) continue;
    var d = (golf(op, z.where((x) => x.$1 < midden)).fase - golf(op, z.where((x) => x.$1 >= midden)).fase).abs();
    if (d > math.pi) d = 2 * math.pi - d;
    if (d * 180 / math.pi < kDraaiFase) return uit(Draaisoort.plaat, toeren, beste);
  }
  if (rest > kDraaiOnrust) return null;
  return uit(tril < kDraaiStil ? Draaisoort.digitaal : Draaisoort.geenDraai, 0, hoogste);
}
