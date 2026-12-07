/// Speaker & Room DSP: de rekenkant (Saber, 07-12-2026). Puur — geen mpv, geen ffmpeg, geen bestanden — zodat elke regel
/// hier na te rekenen is.
///
/// **Eén filterketen voor twee spelers.** mpv (pc, Mac, gsm, Shield) en ffmpeg (de bewerkte stroom naar de KEF) krijgen
/// letterlijk dezelfde lavfi-tekst uit [lavfiKeten]. Twee vertalingen van één profiel lopen uiteen zodra er één wordt
/// bijgesteld.
///
/// **Waarom de preamp hier gerekend wordt en niet in mpv.** mpv kapt elk float-monster boven 1,0 af zodra zijn eigen
/// versterking niet precies 1 is (volume of "Gelijk volume": `MPCLAMP` in audio/out/ao.c). Een EQ-boost vóór die stap
/// clipt dus gegarandeerd tenzij de preamp hem eerst ruimte geeft — in dezelfde keten, vóór de filters.
///
/// **Waarom de top van de HELE curve.** Filters die overlappen tellen op: in het bureauprofiel geven 500 Hz +0,8 en
/// 1800 Hz +1,0 samen ergens tussenin meer dan elk apart, en een lage shelf met Q boven 0,707 schiet iets voorbij zijn
/// eigen gain. Saber koos 07-12-2026 de echte top + 1 dB, en dat de laagste preamp wint ([werkelijkePreamp]).
library;

import 'dart:math' as math;

enum FilterSoort { lowShelf, peaking, highShelf }

/// Hoe het volume van een apparaat werkt (Saber 07-12-2026: per apparaat kiesbaar).
///
/// - [normaal]: de volumeknop van de app doet wat hij altijd deed.
/// - [vast]: de app staat op 100 % en regelt niets; het volume zit op de speaker of de versterker. EQ en "Gelijk volume"
///   blijven werken.
/// - [bitPerfect]: vast op 100 %, geen EQ, geen "Gelijk volume", en op de pc/Mac de exclusieve modus — de Windows-mixer
///   en zijn omzetting naar 48 kHz eruit.
enum VolumeStand { normaal, vast, bitPerfect }

/// Het volume dat de speler krijgt (0–100). Bit-perfect: altijd 100, ook gedempt (er wordt niets aan het signaal
/// gedaan). Vast 100 %: 100, gedempt 25. Normaal: het volume van de app, gedempt een kwart.
double volumeVoorStand(VolumeStand s, {required double volume, required bool gedempt}) => switch (s) {
      VolumeStand.bitPerfect => 100,
      VolumeStand.vast => gedempt ? 25 : 100,
      VolumeStand.normaal => gedempt ? volume * 0.25 : volume,
    };

/// De luidheidscorrectie (Gelijk volume, dB) die de speler krijgt: bit-perfect raakt het signaal niet aan, dus 0.
double luidheidVoorStand(VolumeStand s, double db) => s == VolumeStand.bitPerfect ? 0.0 : db;

const int kDspBanden = 5;
const double kPreampMin = -15, kPreampMax = 0;
const double kGainMin = -12, kGainMax = 12;
const double kQMin = 0.3, kQMax = 10;
const double kHzMin = 20, kHzMax = 20000;
const double kHoogdoorlaatMin = 40, kHoogdoorlaatMax = 120;

/// De veiligheidsmarge boven de top van de curve (Saber: "plus −1 dB veiligheidsmarge").
const double kHeadroomMarge = 1.0;

class EqBand {
  const EqBand({required this.soort, required this.hz, this.db = 0, this.q = 1, this.aan = false});

  final FilterSoort soort;
  final double hz;
  final double db;
  final double q;
  final bool aan;

  /// Telt deze band mee? Een band op 0 dB doet niets, ook als hij aan staat.
  bool get werkt => aan && db != 0;

  EqBand kopie({FilterSoort? soort, double? hz, double? db, double? q, bool? aan}) => EqBand(
      soort: soort ?? this.soort,
      hz: (hz ?? this.hz).clamp(kHzMin, kHzMax).toDouble(),
      db: (db ?? this.db).clamp(kGainMin, kGainMax).toDouble(),
      q: (q ?? this.q).clamp(kQMin, kQMax).toDouble(),
      aan: aan ?? this.aan);

  Map<String, dynamic> toJson() => {'soort': soort.name, 'hz': hz, 'db': db, 'q': q, 'aan': aan};

  static EqBand vanJson(Map m) => EqBand(
        soort: FilterSoort.values.firstWhere((s) => s.name == m['soort'], orElse: () => FilterSoort.peaking),
        hz: ((m['hz'] as num?) ?? 1000).toDouble().clamp(kHzMin, kHzMax).toDouble(),
        db: ((m['db'] as num?) ?? 0).toDouble().clamp(kGainMin, kGainMax).toDouble(),
        q: ((m['q'] as num?) ?? 1).toDouble().clamp(kQMin, kQMax).toDouble(),
        aan: (m['aan'] as bool?) ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is EqBand && other.soort == soort && other.hz == hz && other.db == db && other.q == q && other.aan == aan;

  @override
  int get hashCode => Object.hash(soort, hz, db, q, aan);
}

class DspProfiel {
  const DspProfiel({
    required this.id,
    required this.naam,
    this.preamp = 0,
    required this.banden,
    this.hoogdoorlaatAan = false,
    this.hoogdoorlaatHz = 80,
  });

  final String id;
  final String naam;

  /// Wat jij als preamp invult (dB, ≤ 0). Wat er werkelijk gebruikt wordt: [werkelijkePreamp].
  final double preamp;
  final List<EqBand> banden;

  /// High-pass, 24 dB/oct Linkwitz-Riley (Saber 07-12-2026), 40–120 Hz, standaard uit.
  final bool hoogdoorlaatAan;
  final double hoogdoorlaatHz;

  bool get standaard => kStandaardIds.contains(id);

  DspProfiel kopie({String? id, String? naam, double? preamp, List<EqBand>? banden, bool? hoogdoorlaatAan,
          double? hoogdoorlaatHz}) =>
      DspProfiel(
        id: id ?? this.id,
        naam: naam ?? this.naam,
        preamp: (preamp ?? this.preamp).clamp(kPreampMin, kPreampMax).toDouble(),
        banden: banden ?? this.banden,
        hoogdoorlaatAan: hoogdoorlaatAan ?? this.hoogdoorlaatAan,
        hoogdoorlaatHz: (hoogdoorlaatHz ?? this.hoogdoorlaatHz).clamp(kHoogdoorlaatMin, kHoogdoorlaatMax).toDouble(),
      );

  DspProfiel metBand(int i, EqBand b) => kopie(banden: [for (var j = 0; j < banden.length; j++) j == i ? b : banden[j]]);

  Map<String, dynamic> toJson() => {
        'id': id,
        'naam': naam,
        'preamp': preamp,
        'banden': [for (final b in banden) b.toJson()],
        'hpf_aan': hoogdoorlaatAan,
        'hpf_hz': hoogdoorlaatHz,
      };

  static DspProfiel? vanJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    if (id is! String || id.isEmpty) return null;
    final ruw = [for (final b in (o['banden'] as List?) ?? const []) if (b is Map) EqBand.vanJson(b)];
    // Altijd precies vijf banden: een kortere lijst (oud of half) vult aan met lege, een langere wordt afgekapt.
    final banden = [
      for (var i = 0; i < kDspBanden; i++) i < ruw.length ? ruw[i] : _legeBanden[i],
    ];
    return DspProfiel(
      id: id,
      naam: ((o['naam'] as String?) ?? '').trim().isEmpty ? 'Profiel' : (o['naam'] as String).trim(),
      preamp: ((o['preamp'] as num?) ?? 0).toDouble().clamp(kPreampMin, kPreampMax).toDouble(),
      banden: banden,
      hoogdoorlaatAan: (o['hpf_aan'] as bool?) ?? false,
      hoogdoorlaatHz:
          ((o['hpf_hz'] as num?) ?? 80).toDouble().clamp(kHoogdoorlaatMin, kHoogdoorlaatMax).toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DspProfiel &&
      other.id == id &&
      other.naam == naam &&
      other.preamp == preamp &&
      other.hoogdoorlaatAan == hoogdoorlaatAan &&
      other.hoogdoorlaatHz == hoogdoorlaatHz &&
      _zelfdeBanden(other.banden, banden);

  @override
  int get hashCode => Object.hash(id, naam, preamp, hoogdoorlaatAan, hoogdoorlaatHz, Object.hashAll(banden));
}

bool _zelfdeBanden(List<EqBand> a, List<EqBand> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Vijf lege banden, verspreid over het spectrum: wat een nieuw profiel krijgt, en waarmee een kort profiel aanvult.
const List<EqBand> _legeBanden = [
  EqBand(soort: FilterSoort.lowShelf, hz: 80, q: 0.7),
  EqBand(soort: FilterSoort.peaking, hz: 250, q: 1),
  EqBand(soort: FilterSoort.peaking, hz: 1000, q: 1),
  EqBand(soort: FilterSoort.peaking, hz: 4000, q: 1),
  EqBand(soort: FilterSoort.highShelf, hz: 10000, q: 0.7),
];

List<EqBand> legeBanden() => List.of(_legeBanden);

const String kPuurId = 'puur';
const Set<String> kStandaardIds = {kPuurId, 'kef_bureau', 'amp_passief', 'sonos_move'};

/// De vier profielen van Saber (07-12-2026), letterlijk zoals hij ze opgaf. De preamp van de laatste twee zakt
/// vanzelf verder ([werkelijkePreamp]): +1,8 dB vraagt −2,8, +1,0 dB vraagt −2,0.
List<DspProfiel> standaardProfielen() => const [
      DspProfiel(id: kPuurId, naam: 'Pure / Bit-Perfect', banden: _legeBanden),
      DspProfiel(id: 'kef_bureau', naam: 'KEF LS50 Wireless II – Bureau (5 cm muur)', preamp: -2.5, banden: [
        EqBand(soort: FilterSoort.peaking, hz: 155, db: -2.2, q: 1.5, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 500, db: 0.8, q: 1.0, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 1800, db: 1.0, q: 1.2, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 4000, q: 1),
        EqBand(soort: FilterSoort.highShelf, hz: 10000, q: 0.7),
      ]),
      DspProfiel(id: 'amp_passief', naam: 'Amp + KEF LS50 Passive (Woonkamer)', preamp: -2.5, banden: [
        EqBand(soort: FilterSoort.lowShelf, hz: 65, db: 1.8, q: 0.8, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 1800, db: 0.8, q: 1.2, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 250, q: 1),
        EqBand(soort: FilterSoort.peaking, hz: 4000, q: 1),
        EqBand(soort: FilterSoort.highShelf, hz: 10000, q: 0.7),
      ]),
      DspProfiel(id: 'sonos_move', naam: 'Sonos Move (Buiten / Losstaand)', preamp: -1.5, banden: [
        EqBand(soort: FilterSoort.peaking, hz: 130, db: -1.5, q: 1.4, aan: true),
        EqBand(soort: FilterSoort.highShelf, hz: 7000, db: 1.0, q: 0.7, aan: true),
        EqBand(soort: FilterSoort.peaking, hz: 1000, q: 1),
        EqBand(soort: FilterSoort.peaking, hz: 4000, q: 1),
        EqBand(soort: FilterSoort.lowShelf, hz: 80, q: 0.7),
      ]),
    ];

DspProfiel? standaardVoor(String id) {
  for (final p in standaardProfielen()) {
    if (p.id == id) return p;
  }
  return null;
}

// ── Rekenen ───────────────────────────────────────────────────────────────────────────────────────────────────────────

/// De coëfficiënten van één biquad volgens het Audio EQ Cookbook (R. Bristow-Johnson), met `alpha = sin(w0)/(2Q)` —
/// precies wat ffmpeg doet voor `equalizer`/`bass`/`treble`/`highpass` met `t=q` (libavfilter/af_biquads.c).
({double b0, double b1, double b2, double a0, double a1, double a2}) _biquad(
    FilterSoort? soort, double hz, double db, double q, double fs) {
  final w0 = 2 * math.pi * hz / fs;
  final c = math.cos(w0), s = math.sin(w0);
  final alpha = s / (2 * q);
  if (soort == null) {
    // Hoogdoorlaat, tweede orde.
    return (b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha);
  }
  final a = math.pow(10, db / 40).toDouble();
  switch (soort) {
    case FilterSoort.peaking:
      return (b0: 1 + alpha * a, b1: -2 * c, b2: 1 - alpha * a, a0: 1 + alpha / a, a1: -2 * c, a2: 1 - alpha / a);
    case FilterSoort.lowShelf:
      final r = 2 * math.sqrt(a) * alpha;
      return (
        b0: a * ((a + 1) - (a - 1) * c + r),
        b1: 2 * a * ((a - 1) - (a + 1) * c),
        b2: a * ((a + 1) - (a - 1) * c - r),
        a0: (a + 1) + (a - 1) * c + r,
        a1: -2 * ((a - 1) + (a + 1) * c),
        a2: (a + 1) + (a - 1) * c - r,
      );
    case FilterSoort.highShelf:
      final r = 2 * math.sqrt(a) * alpha;
      return (
        b0: a * ((a + 1) + (a - 1) * c + r),
        b1: -2 * a * ((a - 1) + (a + 1) * c),
        b2: a * ((a + 1) + (a - 1) * c - r),
        a0: (a + 1) - (a - 1) * c + r,
        a1: 2 * ((a - 1) - (a + 1) * c),
        a2: (a + 1) - (a - 1) * c - r,
      );
  }
}

double _modulusDb(({double b0, double b1, double b2, double a0, double a1, double a2}) k, double f, double fs) {
  final w = 2 * math.pi * f / fs;
  final c1 = math.cos(w), s1 = math.sin(w), c2 = math.cos(2 * w), s2 = math.sin(2 * w);
  final tr = k.b0 + k.b1 * c1 + k.b2 * c2, ti = k.b1 * s1 + k.b2 * s2;
  final nr = k.a0 + k.a1 * c1 + k.a2 * c2, ni = k.a1 * s1 + k.a2 * s2;
  return 10 * math.log((tr * tr + ti * ti) / (nr * nr + ni * ni)) / math.ln10;
}

/// Wat één band doet bij [f] Hz (dB), op bemonsteringsfrequentie [fs].
double bandDb(EqBand b, double f, {double fs = 48000}) {
  if (!b.werkt || b.hz >= fs / 2) return 0;
  return _modulusDb(_biquad(b.soort, b.hz, b.db, b.q, fs), f, fs);
}

/// De hoogdoorlaat bij [f] Hz: Linkwitz-Riley 24 dB/oct = twee keer dezelfde Butterworth van de tweede orde (Q = 1/√2).
/// Precies wat twee `highpass=...:t=q:w=0.707107` achter elkaar doen.
double hoogdoorlaatDb(double fc, double f, {double fs = 48000}) =>
    2 * _modulusDb(_biquad(null, fc, 0, math.sqrt1_2, fs), f, fs);

/// De hele curve van [p] bij [f] Hz, ZONDER preamp (dB).
double curveDb(DspProfiel p, double f, {double fs = 48000}) {
  var d = 0.0;
  for (final b in p.banden) {
    d += bandDb(b, f, fs: fs);
  }
  if (p.hoogdoorlaatAan) d += hoogdoorlaatDb(p.hoogdoorlaatHz, f, fs: fs);
  return d;
}

/// De meetpunten voor de top: 480 punten logaritmisch van 20 Hz tot 20 kHz.
final List<double> kMeetpunten = [
  for (var i = 0; i <= 480; i++) kHzMin * math.pow(kHzMax / kHzMin, i / 480).toDouble(),
];

/// Op deze drie frequenties gerekend: de biquad wordt dichter bij Nyquist een beetje anders (een hoge shelf op 44,1 kHz
/// tegenover 96 kHz). De hoogste telt.
const List<double> _fsVoorTop = [44100, 48000, 96000];

/// De hoogste versterking van de hele curve over 20 Hz–20 kHz (dB). Nul of minder: het profiel versterkt nergens.
double curveTop(DspProfiel p) {
  var top = double.negativeInfinity;
  final punten = [...kMeetpunten, for (final b in p.banden) if (b.werkt && b.hz <= kHzMax) b.hz];
  for (final fs in _fsVoorTop) {
    for (final f in punten) {
      final d = curveDb(p, f, fs: fs);
      if (d > top) top = d;
    }
  }
  return top;
}

/// De preamp die werkelijk gebruikt wordt (dB, ≤ 0): jouw getal, tenzij dat niet ver genoeg zakt. Versterkt de curve
/// ergens, dan minstens −(top + 1 dB). Afgerond naar beneden op 0,01 dB, zodat afronden nooit aan de verkeerde kant valt.
double werkelijkePreamp(DspProfiel p) {
  var g = math.min(p.preamp, 0.0);
  final top = curveTop(p);
  if (top > 0) g = math.min(g, -(top + kHeadroomMarge));
  return (g * 100).floorToDouble() / 100;
}

/// Doet de auto-headroom iets: zakt hij verder dan jouw getal?
bool preampAutomatisch(DspProfiel p) => werkelijkePreamp(p) < (math.min(p.preamp, 0.0) * 100).floorToDouble() / 100;

/// Doet dit profiel helemaal niets? Dan geen filterketen en blijft het signaal onaangeroerd.
bool isPuur(DspProfiel p) => !p.hoogdoorlaatAan && p.preamp == 0 && !p.banden.any((b) => b.werkt);

String _getal(double v, [int d = 2]) {
  final t = v.toStringAsFixed(d);
  return t == '-0.${'0' * d}' ? '0.${'0' * d}' : t;
}

/// De filterketen voor lavfi (mpv: `af=lavfi=[…]`, ffmpeg: `-af …`), of null als het profiel niets doet.
///
/// - `aformat=sample_fmts=dbl` vooraan: alles daarna rekent in 64-bit zwevende komma.
/// - De preamp als eerste filter (`volume=volume=…dB:precision=double`), zodat geen enkele band de ruimte overschrijdt.
/// - `bass`/`treble` in plaats van `lowshelf`/`highshelf`: hetzelfde filter, maar bestaat in elke ffmpeg-versie.
/// - Een hoogdoorlaat van 24 dB/oct: twee keer dezelfde Butterworth van de tweede orde.
String? lavfiKeten(DspProfiel p) {
  if (isPuur(p)) return null;
  // `volume=volume=…`: zonder optienaam las FFmpeg 6.0 "-2.50dB" niet (gemeten 07-12-2026).
  final delen = <String>['aformat=sample_fmts=dbl', 'volume=volume=${_getal(werkelijkePreamp(p))}dB:precision=double'];
  if (p.hoogdoorlaatAan) {
    final hpf = 'highpass=f=${_getal(p.hoogdoorlaatHz, 1)}:t=q:w=0.707107';
    delen..add(hpf)..add(hpf);
  }
  for (final b in p.banden) {
    if (!b.werkt) continue;
    final naam = switch (b.soort) {
      FilterSoort.peaking => 'equalizer',
      FilterSoort.lowShelf => 'bass',
      FilterSoort.highShelf => 'treble',
    };
    // De shelves van ffmpeg gedragen zich als Q×√2 (gemeten 07-12-2026: bass Q 0,8 = RBJ-Q 1,131 tot op 0,005 dB);
    // de peaking-filter volgt RBJ gewoon. Zo is jouw Q overal dezelfde Q.
    final w = b.soort == FilterSoort.peaking ? b.q : b.q / math.sqrt2;
    delen.add('$naam=f=${_getal(b.hz, 1)}:t=q:w=${_getal(w, 4)}:g=${_getal(b.db)}');
  }
  return delen.join(',');
}

/// Voor mpv: de keten in een `lavfi=[…]`-filter, of leeg (geen filters).
String mpvAf(String? keten) => keten == null ? '' : 'lavfi=[$keten]';

// ── Over de lijn ──────────────────────────────────────────────────────────────────────────────────────────────────────

/// Een profiel als korte, URL-veilige code (`eq=` op een stroomadres): alleen getallen, letters en `~ _ . -`. De pc bouwt
/// er zelf de keten uit ([profielUitCode] → [lavfiKeten]); er gaat nooit filtertekst van een toestel naar ffmpeg.
///
/// Vorm: `1~<preamp>~<hpf 0/1>~<hpf Hz>~<band>~…`, met per werkende band `<L|P|H><Hz>_<dB>_<Q>`.
String eqCode(DspProfiel p) {
  final banden = [
    for (final b in p.banden)
      if (b.werkt)
        '${switch (b.soort) { FilterSoort.lowShelf => 'L', FilterSoort.peaking => 'P', FilterSoort.highShelf => 'H' }}'
            '${_getal(b.hz, 1)}_${_getal(b.db)}_${_getal(b.q, 3)}',
  ];
  return ['1', _getal(p.preamp), p.hoogdoorlaatAan ? '1' : '0', _getal(p.hoogdoorlaatHz, 1), ...banden].join('~');
}

/// Terug van [eqCode], met elk getal binnen zijn grenzen. Null voor alles wat niet klopt.
DspProfiel? profielUitCode(String? code) {
  if (code == null || code.length > 400) return null;
  final d = code.split('~');
  if (d.length < 4 || d.length > 4 + kDspBanden || d[0] != '1') return null;
  final pre = double.tryParse(d[1]), hz = double.tryParse(d[3]);
  if (pre == null || hz == null || (d[2] != '0' && d[2] != '1')) return null;
  final banden = <EqBand>[];
  for (final s in d.skip(4)) {
    if (s.isEmpty) return null;
    final soort = switch (s[0]) {
      'L' => FilterSoort.lowShelf,
      'P' => FilterSoort.peaking,
      'H' => FilterSoort.highShelf,
      _ => null,
    };
    final g = s.substring(1).split('_');
    if (soort == null || g.length != 3) return null;
    final f = double.tryParse(g[0]), db = double.tryParse(g[1]), q = double.tryParse(g[2]);
    if (f == null || db == null || q == null || !f.isFinite || !db.isFinite || !q.isFinite) return null;
    banden.add(const EqBand(soort: FilterSoort.peaking, hz: 1000).kopie(soort: soort, hz: f, db: db, q: q, aan: true));
  }
  if (!pre.isFinite || !hz.isFinite) return null;
  return DspProfiel(
    id: 'lijn',
    naam: 'lijn',
    banden: [for (var i = 0; i < kDspBanden; i++) i < banden.length ? banden[i] : _legeBanden[i]],
  ).kopie(preamp: pre, hoogdoorlaatAan: d[2] == '1', hoogdoorlaatHz: hz);
}

/// Hangt `eq=<code>` aan een stroomadres van de pc, of laat het adres zoals het is (geen code, of geen stroom van de pc).
String metEq(String url, String? code) {
  if (code == null || !url.contains('/stream/')) return url;
  return '$url${url.contains('?') ? '&' : '?'}eq=$code';
}

/// De profielcode in een stroomadres, of null (geen stroom van de pc, of geen EQ).
String? eqUitUrl(String? url) {
  if (url == null || !url.startsWith('http')) return null;
  return Uri.tryParse(url)?.queryParameters['eq'];
}

/// Het adres zonder `eq=` (de vooruitgehaalde kopie op een gsm blijft het origineel).
String zonderEq(String url) {
  if (!url.contains('eq=')) return url;
  final u = Uri.tryParse(url);
  if (u == null || !u.queryParameters.containsKey('eq')) return url;
  final rest = {...u.queryParameters}..remove('eq');
  // `queryParameters: null` laat de oude vraag staan; een lege vraag haalt hem weg (het '?' gaat hieronder).
  final schoon = (rest.isEmpty ? u.replace(query: '') : u.replace(queryParameters: rest)).toString();
  return schoon.endsWith('?') ? schoon.substring(0, schoon.length - 1) : schoon;
}

/// Moet het spelende nummer opnieuw open omdat de DSP veranderde? Ja als de profielcode anders is, of als het van het
/// bestand naar een stroom gaat of omgekeerd (op de pc: een profiel aan of uit). Een ander plafond alleen is niet van
/// hier (zie `heropenVoorStand`).
bool dspAnders({required String geopend, required String nu}) =>
    geopend.startsWith('http') != nu.startsWith('http') || eqUitUrl(geopend) != eqUitUrl(nu);

// ── Apparaten ─────────────────────────────────────────────────────────────────────────────────────────────────────────

/// De sleutel van een geluidsuitgang van dit toestel (mpv `audio-device`; `auto` = de systeemuitgang).
String uitgangSleutel(String mpvApparaat) => 'uit:${mpvApparaat.isEmpty ? 'auto' : mpvApparaat}';

/// De sleutel van een netwerkspeaker (renderer-id).
String speakerSleutel(String rendererId) => 'spk:$rendererId';
