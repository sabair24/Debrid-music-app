/// AI-afspeellijsten: een lijst die de AI voorstelt, die je eerst ziet en bewerkt voor er iets gedownload wordt.
///
/// Saber, 23-11-2026, bij "Zeg wat je wil horen" → *"maak me een lijst van 200 kerstliedjes, klasiekers, maar ook
/// modernere liedjes"*: *"ik wil dat AI ook afspeel lijsten kan maken, met op voorhand een lijst zonder iets te
/// downloaden om te kijken wat hij voorstelt, eventueel liedjes eruit haalt of toevoegd"*. Zijn keuzes (zie het
/// geheugen, ai-afspeellijsten-keuzes-23-11):
///  * vooral nieuwe nummers — wat hij al heeft, telt hoogstens voor [kAiLijstEigenAandeel] mee;
///  * hoogstens [kAiLijstPerArtiest] nummers per artiest;
///  * de volgorde is een opbouw van de AI (schudden kan met de gewone knop);
///  * elk nummer krijgt een hoek, voor de mix ([kiesMix]);
///  * een reserve ([AiLijstVoorstel.reserve]) voor ↻ vervangen en de mix, zonder een nieuwe vraag;
///  * bijsturen met een zin geeft eerst het verschil ([Bijsturing]), en pas na "overnemen" verandert de lijst.
///
/// Elk voorstel wordt daarna nagetrokken (Deezer, iTunes, je eigen bibliotheek): wat niemand kent, staat grijs als
/// "niet gevonden, misschien verzonnen" en standaard uit de lijst ([LijstBron.nergens]). Gemeten op 22-10-2026: van
/// acht nummers die geen catalogus kende, had het model er zeven aan de verkeerde artiest gegeven.
library;

import 'radiokeuze.dart' show artiestSleutel, basisTitel;

/// Hoeveel nummers per artiest (Saber: "Hoogstens 2").
const int kAiLijstPerArtiest = 2;

/// Zoveel van de lijst mag hoogstens uit je eigen bibliotheek komen (Saber: "Vooral nieuw").
const double kAiLijstEigenAandeel = 0.1;

/// Zoveel nummers als de zin geen aantal noemt.
const int kAiLijstStandaard = 50;

/// Meer vraagt de app nooit in één keer: het antwoord moet in één keer passen (zie [kAiLijstMaxTokens]).
const int kAiLijstHoogstens = 300;

/// Zo lang telt een nummer waarvan de lengte nog niet bekend is.
const int kAiLijstGemiddeld = 210;

/// De reserve: de helft van de lijst erbij, minstens 15, hoogstens 100.
int aiLijstReserve(int aantal) => (aantal / 2).round().clamp(15, 100);

/// Ruimte voor het antwoord: een regel kost ~30 tokens; 300 nummers + 100 reserve passen ruim.
const int kAiLijstMaxTokens = 32000;

/// Hetzelfde voor één stuk van een grote lijst: 40 regels, en het denken.
const int kAiLijstStukTokens = 16000;

/// Tot zoveel nummers in één antwoord; daarboven in stukken van [kAiLijstPerStuk], [kAiLijstTegelijk] tegelijk.
///
/// Saber, 31-12-2026, vroeg 300 nummers voor oudejaarsavond: na 8 minuten was dat ene antwoord nog niet af, en brak de app
/// het af. Een stuk is er na een halve minuut.
const int kAiLijstInEenKeer = 60;
const int kAiLijstPerStuk = 30;
const int kAiLijstTegelijk = 5;

/// Waar een nummer gevonden werd.
enum LijstBron {
  /// Nog niet nagetrokken.
  bezig,
  deezer,
  itunes,

  /// In je eigen bibliotheek: meteen in jouw kwaliteit.
  eigen,

  /// Alleen op Soulseek (de proef vond hem).
  soulseek,

  /// Niemand kent hem: misschien verzonnen. Standaard uit de lijst.
  nergens,
}

/// Eén regel van een AI-lijst.
class LijstNummer {
  LijstNummer({
    required this.artiest,
    required this.titel,
    this.jaar,
    this.hoek = '',
    this.bron = LijstBron.bezig,
    this.hoes,
    this.seconden = 0,
    this.album = '',
    this.deezerId = 0,
    this.fragment,
    this.eigenId,
    bool? aan,
  }) : aan = aan ?? true;

  final String artiest;
  final String titel;
  final int? jaar;

  /// De hoek volgens de AI ("Klassiekers", "Modern", "Nederlandstalig"…), voor de mix.
  final String hoek;

  LijstBron bron;
  String? hoes;
  int seconden;
  String album;
  int deezerId;

  /// Een fragment van 30 s (Deezer of iTunes), zonder iets te downloaden.
  String? fragment;

  /// Het gedeelde id van het nummer in je bibliotheek, zodra het er is (eigen, of na het halen).
  String? eigenId;

  /// Staat hij in de lijst? Een niet-gevonden nummer staat er standaard uit.
  bool aan;

  String get sleutel => '${artiestSleutel(artiest)}|${basisTitel(titel)}';

  bool get gevonden => bron != LijstBron.bezig && bron != LijstBron.nergens;

  Map<String, dynamic> toJson() => {
        'a': artiest,
        't': titel,
        if (jaar != null) 'j': jaar,
        if (hoek.isNotEmpty) 'h': hoek,
        'b': bron.name,
        if (hoes != null) 'c': hoes,
        if (seconden > 0) 's': seconden,
        if (album.isNotEmpty) 'al': album,
        if (deezerId > 0) 'd': deezerId,
        if (fragment != null) 'f': fragment,
        if (eigenId != null) 'id': eigenId,
        if (!aan) 'uit': true,
      };

  static LijstNummer? fromJson(Object? m) {
    if (m is! Map) return null;
    final a = '${m['a'] ?? ''}'.trim(), t = '${m['t'] ?? ''}'.trim();
    if (a.isEmpty || t.isEmpty) return null;
    return LijstNummer(
      artiest: a,
      titel: t,
      jaar: (m['j'] as num?)?.toInt(),
      hoek: '${m['h'] ?? ''}',
      bron: LijstBron.values.where((b) => b.name == m['b']).firstOrNull ?? LijstBron.bezig,
      hoes: m['c'] as String?,
      seconden: (m['s'] as num?)?.toInt() ?? 0,
      album: '${m['al'] ?? ''}',
      deezerId: (m['d'] as num?)?.toInt() ?? 0,
      fragment: m['f'] as String?,
      eigenId: m['id'] as String?,
      aan: m['uit'] != true,
    );
  }
}

/// Een hoek en zijn aandeel in procenten, zoals de AI hem voorstelde.
typedef LijstHoek = ({String naam, int aandeel});

/// Wat de AI voorstelde: de lijst (in de volgorde van de opbouw) en een reserve.
class AiLijstVoorstel {
  AiLijstVoorstel({
    required this.naam,
    required this.zin,
    required this.hoeken,
    required this.nummers,
    required this.reserve,
    this.aantal = kAiLijstStandaard,
    this.minuten = 0,
    this.verzameling,
  });

  String naam;

  /// De verzameling waar wat gehaald wordt naartoe gaat (Saber: "In een eigen verzameling"); gezet bij het opslaan.
  String? verzameling;
  final String zin;
  List<LijstHoek> hoeken;
  final List<LijstNummer> nummers;
  final List<LijstNummer> reserve;

  /// Hoeveel nummers de lijst hoort te hebben (wat de zin vroeg).
  int aantal;

  /// De speelduur die de zin vroeg ("zeker 7 uur"), in minuten; 0 als hij geen duur noemde. Zie [vulAan].
  final int minuten;

  /// Wat er nu in de lijst staat.
  List<LijstNummer> get actief => [for (final n in nummers) if (n.aan) n];

  /// Hoe lang de lijst speelt.
  int get seconden => actief.fold(0, (a, n) => a + (n.seconden > 0 ? n.seconden : kAiLijstGemiddeld));

  /// Hoeveel seconden er nog tekort is voor de gevraagde speelduur.
  int get tekort => (minuten * 60 - seconden).clamp(0, 1 << 31);

  Map<String, dynamic> toJson() => {
        'naam': naam,
        'zin': zin,
        'aantal': aantal,
        if (minuten > 0) 'minuten': minuten,
        if (verzameling != null) 'verzameling': verzameling,
        'hoeken': [for (final h in hoeken) {'naam': h.naam, 'aandeel': h.aandeel}],
        'nummers': [for (final n in nummers) n.toJson()],
        'reserve': [for (final n in reserve) n.toJson()],
      };

  static AiLijstVoorstel? fromJson(Object? m) {
    if (m is! Map) return null;
    List<LijstNummer> lees(Object? l) =>
        [for (final x in (l is List ? l : const [])) ?LijstNummer.fromJson(x)];
    return AiLijstVoorstel(
      naam: '${m['naam'] ?? ''}',
      zin: '${m['zin'] ?? ''}',
      aantal: (m['aantal'] as num?)?.toInt() ?? kAiLijstStandaard,
      minuten: (m['minuten'] as num?)?.toInt() ?? 0,
      verzameling: m['verzameling'] is String && (m['verzameling'] as String).trim().isNotEmpty ? m['verzameling'] as String : null,
      hoeken: [
        for (final h in (m['hoeken'] is List ? m['hoeken'] as List : const []))
          if (h is Map && '${h['naam'] ?? ''}'.trim().isNotEmpty)
            (naam: '${h['naam']}'.trim(), aandeel: (h['aandeel'] as num?)?.toInt() ?? 0),
      ],
      nummers: lees(m['nummers']),
      reserve: lees(m['reserve']),
    );
  }
}

/// Het schema voor [aiLijstPrompt]. Zonder getalgrenzen: de Messages-API weigert `minimum` en `maxItems`.
Map<String, dynamic> aiLijstSchema() {
  Map<String, dynamic> nummer() => {
        'type': 'object',
        'properties': {
          'artiest': {'type': 'string', 'description': 'De naam zoals op de plaat.'},
          'titel': {'type': 'string', 'description': 'De titel zoals op de plaat, zonder "Remix", "Live" of "Remastered".'},
          'jaar': {'type': 'integer', 'description': 'Het jaar van de oorspronkelijke opname.'},
          'hoek': {'type': 'string', 'description': 'Eén van de hoeken hierboven, letterlijk.'},
        },
        'required': ['artiest', 'titel', 'jaar', 'hoek'],
        'additionalProperties': false,
      };
  return {
    'type': 'object',
    'properties': {
      'naam': {'type': 'string', 'description': 'Een korte, mooie naam voor de lijst, in het Nederlands.'},
      'aantal': {'type': 'integer', 'description': 'Hoeveel nummers de luisteraar vroeg.'},
      'minuten': {
        'type': 'integer',
        'description': 'De speelduur die de luisteraar vroeg, in minuten ("zeker 7 uur" = 420); 0 als hij geen duur noemde.',
      },
      'hoeken': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'naam': {'type': 'string'},
            'aandeel': {'type': 'integer', 'description': 'Procent van de lijst.'},
          },
          'required': ['naam', 'aandeel'],
          'additionalProperties': false,
        },
      },
      'nummers': {'type': 'array', 'items': nummer()},
      'reserve': {'type': 'array', 'items': nummer()},
    },
    'required': ['naam', 'aantal', 'minuten', 'hoeken', 'nummers', 'reserve'],
    'additionalProperties': false,
  };
}

/// De vraag voor een nieuwe lijst. [eigen]: een greep uit wat hij al heeft ("artiest — titel"), zodat de AI vooral
/// iets anders kiest.
String aiLijstPrompt(String zin, {List<String> eigen = const []}) => '''
Iemand gebruikt een muziekapp en vraagt om een afspeellijst: "$zin"

Stel die lijst samen.

1. Hoeveel: zoveel als hij vraagt; zegt hij niets, $kAiLijstStandaard. Nooit meer dan $kAiLijstHoogstens. Zet dat getal in "aantal".
   Vraagt hij een speelduur ("een feest van 7 uur"), dan telt die: zet hem in "minuten" en deel hem door 3,5 voor het
   aantal, naar boven afgerond (7 uur = 120 nummers). Noemt hij geen duur: "minuten" is 0.
2. Alleen nummers die BESTAAN, met de artiest en de titel zoals op de plaat. Elk nummer wordt opgezocht in een
   muziekcatalogus; een verzonnen titel of een nummer bij de verkeerde artiest verdwijnt.
3. Hoogstens $kAiLijstPerArtiest nummers per artiest, in de lijst en de reserve samen.
4. Vooral nummers die hij nog niet heeft. Wat hij al heeft (een greep): ${eigen.isEmpty ? '(onbekend)' : eigen.take(80).join('; ')}
5. Verdeel de lijst in 2 tot 5 hoeken die bij de vraag passen (bijvoorbeeld "Klassiekers", "Modern", "Nederlandstalig"),
   met een aandeel in procenten dat optelt tot 100, en geef elk nummer zijn hoek.
6. De volgorde van "nummers" is de volgorde waarin hij ze hoort: een opbouw die loopt, niet per hoek gegroepeerd en
   niet twee keer dezelfde artiest na elkaar.
7. "reserve": nog ongeveer de helft zoveel andere nummers in dezelfde geest en hoeken — om te vervangen wat hij
   weghaalt. Geen dubbels met "nummers".
8. Geen covers van karaoke- of "tribute"-artiesten, geen live-, remix- of kinderversies tenzij hij daarom vraagt.
9. Een korte naam voor de lijst, in het Nederlands.
''';

/// Een greep uit wat je al hebt ("artiest — titel"), voor [aiLijstPrompt]: gelijk verdeeld over [regels], hoogstens [hoeveel].
List<String> aiLijstEigen(List<String> regels, {int hoeveel = 40}) {
  if (regels.isEmpty) return const [];
  final stap = (regels.length / hoeveel).ceil().clamp(1, regels.length);
  return [for (var i = 0; i < regels.length; i += stap) regels[i]].take(hoeveel).toList();
}

/// Vraagt de zin om een lijst ("maak me een lijst van 200 kerstliedjes", "afspeellijst", "playlist")? Dan staat in
/// "Zeg wat je wil horen" Afspeellijst al aan in plaats van Radio.
bool zinVraagtLijst(String zin) =>
    RegExp(r'\b(afspeel)?lijst(je)?\b|\bplaylist', caseSensitive: false).hasMatch(zin);

/// Eén stuk van een grote lijst: welke hoek, wat er precies in hoort, en hoeveel.
typedef LijstStuk = ({String hoek, String wat, int aantal, int reserve});

/// Hoe een lijst eruit gaat zien, vóór er één nummer gekozen is.
class AiLijstPlan {
  const AiLijstPlan(
      {required this.naam, required this.aantal, required this.minuten, required this.hoeken, required this.stukken});
  final String naam;
  final int aantal;
  final int minuten;
  final List<LijstHoek> hoeken;
  final List<LijstStuk> stukken;
}

/// De vraag naar het plan: hoeveel nummers, welke hoeken, en hoe het werk te verdelen is.
String aiLijstPlanPrompt(String zin) => '''
Iemand gebruikt een muziekapp en vraagt om een afspeellijst: "$zin"

Maak alleen het PLAN voor die lijst, nog geen nummers.

1. Hoeveel: zoveel als hij vraagt; zegt hij niets, $kAiLijstStandaard. Nooit meer dan $kAiLijstHoogstens. Zet dat getal in "aantal".
   Vraagt hij een speelduur ("een feest van 7 uur"), dan telt die: zet hem in "minuten" en deel hem door 3,5 voor het
   aantal, naar boven afgerond (7 uur = 120 nummers). Noemt hij geen duur: "minuten" is 0. Een decennium ("jaren 90",
   "80, 90, 2000") is geen aantal.
2. Verdeel de lijst in 2 tot 5 hoeken die bij de vraag passen, met een aandeel in procenten dat optelt tot 100. Alles wat
   hij noemt, krijgt een plek.
3. "stukken": verdeel het werk in stukken van hoogstens $kAiLijstPerStuk nummers, samen "aantal". Elk stuk hoort bij één hoek
   (letterlijk dezelfde naam) en wordt door iemand anders ingevuld, die de andere stukken niet ziet. Zorg dus dat ze
   elkaar niet overlappen: een ander genre, tijdvak of land. Zeg in "wat" precies wat erin hoort.
4. Een korte naam voor de lijst, in het Nederlands.
''';

/// Het schema voor [aiLijstPlanPrompt].
Map<String, dynamic> aiLijstPlanSchema() {
  Map<String, dynamic> dingen(Map<String, String> velden) => {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {for (final e in velden.entries) e.key: {'type': e.value}},
          'required': [...velden.keys],
          'additionalProperties': false,
        },
      };
  return {
    'type': 'object',
    'properties': {
      'naam': {'type': 'string'},
      'aantal': {'type': 'integer', 'description': 'Hoeveel nummers de luisteraar vroeg.'},
      'minuten': {'type': 'integer', 'description': 'De gevraagde speelduur in minuten; 0 als hij geen duur noemde.'},
      'hoeken': dingen({'naam': 'string', 'aandeel': 'integer'}),
      'stukken': dingen({'hoek': 'string', 'wat': 'string', 'aantal': 'integer'}),
    },
    'required': ['naam', 'aantal', 'minuten', 'hoeken', 'stukken'],
    'additionalProperties': false,
  };
}

/// Leest het antwoord van [aiLijstPlanPrompt]. De stukken tellen altijd op tot minstens het aantal, wat de AI er ook van
/// maakte, en geen enkel is groter dan [kAiLijstPerStuk]: een te groot stuk wordt verdeeld op de beginletter van de
/// artiest, zodat de delen elkaar niet overlappen. Null als er geen plan in staat.
AiLijstPlan? leesAiLijstPlan(Object? j) {
  if (j is! Map) return null;
  final aantal = ((j['aantal'] as num?)?.toInt() ?? 0).clamp(0, kAiLijstHoogstens);
  if (aantal == 0) return null;
  final hoeken = <LijstHoek>[
    for (final h in (j['hoeken'] is List ? j['hoeken'] as List : const []))
      if (h is Map && '${h['naam'] ?? ''}'.trim().isNotEmpty)
        (naam: '${h['naam']}'.trim(), aandeel: ((h['aandeel'] as num?)?.toInt() ?? 0).clamp(0, 100)),
  ];
  var ruw = [
    for (final x in (j['stukken'] is List ? j['stukken'] as List : const []))
      if (x is Map && ((x['aantal'] as num?)?.toInt() ?? 0) > 0)
        (hoek: '${x['hoek'] ?? ''}'.trim(), wat: '${x['wat'] ?? ''}'.trim(), aantal: (x['aantal'] as num).toInt()),
  ].take(20).toList();
  // Geen stukken gekregen: de hoeken zelf.
  if (ruw.isEmpty) {
    ruw = [for (final h in hoeken) if (h.aandeel > 0) (hoek: h.naam, wat: '', aantal: h.aandeel)];
  }
  if (ruw.isEmpty) return null;
  final som = ruw.fold<int>(0, (a, x) => a + x.aantal);
  final reserve = aiLijstReserve(aantal);
  const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  final stukken = <LijstStuk>[];
  for (final x in ruw) {
    final n = (x.aantal * aantal / som).ceil(), delen = (n / kAiLijstPerStuk).ceil();
    for (var d = 0; d < delen; d++) {
      final deel = n ~/ delen + (d < n % delen ? 1 : 0);
      final van = letters[26 * d ~/ delen], tot = letters[26 * (d + 1) ~/ delen - 1];
      stukken.add((
        hoek: x.hoek,
        wat: delen == 1
            ? x.wat
            : '${x.wat}${x.wat.isEmpty ? '' : ' — '}alleen artiesten die met $van tot en met $tot beginnen (zonder "The")',
        aantal: deel,
        reserve: (deel * reserve / aantal).ceil(),
      ));
    }
  }
  return AiLijstPlan(
    naam: '${j['naam'] ?? ''}'.trim(),
    aantal: aantal,
    minuten: ((j['minuten'] as num?)?.toInt() ?? 0).clamp(0, 24 * 60),
    hoeken: hoeken,
    stukken: stukken,
  );
}

/// De vraag voor stuk [i] van [plan].
String aiLijstStukPrompt(String zin, AiLijstPlan plan, int i, {List<String> eigen = const []}) {
  String noem(LijstStuk s) => s.wat.isEmpty ? s.hoek : '${s.hoek}: ${s.wat}';
  final s = plan.stukken[i];
  return '''
Iemand gebruikt een muziekapp en vraagt om een afspeellijst: "$zin"

Die lijst van ${plan.aantal} nummers wordt in stukken gemaakt. Jij doet alleen dit stuk:
${noem(s)}

De andere stukken doet iemand anders; kies daar niets uit:
${[for (var k = 0; k < plan.stukken.length; k++) if (k != i) '- ${noem(plan.stukken[k])}'].join('\n')}

1. "nummers": ${s.aantal} nummers. "reserve": nog ${s.reserve} andere in dezelfde geest, om te vervangen wat hij weghaalt.
2. Alleen nummers die BESTAAN, met de artiest en de titel zoals op de plaat. Elk nummer wordt opgezocht in een
   muziekcatalogus; een verzonnen titel of een nummer bij de verkeerde artiest verdwijnt.
3. Hoogstens $kAiLijstPerArtiest nummers per artiest, in "nummers" en "reserve" samen.
4. Vooral nummers die hij nog niet heeft. Wat hij al heeft (een greep): ${eigen.isEmpty ? '(onbekend)' : eigen.take(80).join('; ')}
5. De volgorde van "nummers" is een opbouw van begin tot einde; de andere stukken worden ertussen geweven.
6. Geen covers van karaoke- of "tribute"-artiesten, geen live-, remix- of kinderversies tenzij hij daarom vraagt.
''';
}

/// Het schema voor [aiLijstStukPrompt].
Map<String, dynamic> aiLijstStukSchema() {
  final nummers = {
    'type': 'array',
    'items': {
      'type': 'object',
      'properties': {
        'artiest': {'type': 'string', 'description': 'De naam zoals op de plaat.'},
        'titel': {'type': 'string', 'description': 'De titel zoals op de plaat, zonder "Remix", "Live" of "Remastered".'},
        'jaar': {'type': 'integer', 'description': 'Het jaar van de oorspronkelijke opname.'},
      },
      'required': ['artiest', 'titel', 'jaar'],
      'additionalProperties': false,
    },
  };
  return {
    'type': 'object',
    'properties': {'nummers': nummers, 'reserve': nummers},
    'required': ['nummers', 'reserve'],
    'additionalProperties': false,
  };
}

/// Maakt één lijst van de antwoorden op [plan]; null is een stuk dat niet kwam. De stukken worden dooreen geweven: het
/// begin van elk stuk komt vooraan, het einde achteraan, en nooit twee keer dezelfde artiest na elkaar als het anders kan.
/// Wat er door dubbels ontbreekt, komt uit de reserve. Null als er niets bruikbaars bij is.
AiLijstVoorstel? weefStukken(AiLijstPlan plan, List<Object?> antwoorden, {required String zin}) {
  List<Map<String, dynamic>> weef(String veld) {
    final uit = <({double plek, int stuk, Map<String, dynamic> n})>[];
    for (var i = 0; i < antwoorden.length; i++) {
      final a = antwoorden[i];
      final l = a is Map && a[veld] is List ? [for (final x in a[veld] as List) if (x is Map) x] : const <Map>[];
      for (var k = 0; k < l.length; k++) {
        uit.add((plek: (k + .5) / l.length, stuk: i, n: {...l[k].cast<String, dynamic>(), 'hoek': plan.stukken[i].hoek}));
      }
    }
    uit.sort((a, b) => a.plek != b.plek ? a.plek.compareTo(b.plek) : a.stuk.compareTo(b.stuk));
    return [for (final x in uit) x.n];
  }

  final v = leesAiLijst({
    'naam': plan.naam,
    'aantal': plan.aantal,
    'minuten': plan.minuten,
    'hoeken': [for (final h in plan.hoeken) {'naam': h.naam, 'aandeel': h.aandeel}],
    'nummers': weef('nummers'),
    'reserve': weef('reserve'),
  }, zin: zin);
  if (v == null) return null;
  while (v.nummers.length < v.aantal) {
    final n = _volgendeUitReserve(v);
    if (n == null) break;
    v.nummers.add(n);
  }
  final l = v.nummers;
  for (var i = 1; i < l.length; i++) {
    final vorige = artiestSleutel(l[i - 1].artiest);
    if (artiestSleutel(l[i].artiest) != vorige) continue;
    final j = l.indexWhere((n) => artiestSleutel(n.artiest) != vorige, i + 1);
    if (j > 0) l.insert(i, l.removeAt(j));
  }
  return v;
}

/// Leest het antwoord van [aiLijstPrompt]: dubbels weg, hoogstens [kAiLijstPerArtiest] per artiest (wat erover gaat,
/// schuift naar de reserve), het aantal begrensd. Null als er niets bruikbaars in staat.
AiLijstVoorstel? leesAiLijst(Object? j, {required String zin}) {
  if (j is! Map) return null;
  final gezien = <String>{};
  final perArtiest = <String, int>{};
  List<LijstNummer> lees(Object? l, {List<LijstNummer>? teveel}) {
    final uit = <LijstNummer>[];
    for (final x in (l is List ? l : const [])) {
      if (x is! Map) continue;
      final a = '${x['artiest'] ?? ''}'.trim(), t = '${x['titel'] ?? ''}'.trim();
      if (a.isEmpty || t.isEmpty) continue;
      final n = LijstNummer(artiest: a, titel: t, jaar: (x['jaar'] as num?)?.toInt(), hoek: '${x['hoek'] ?? ''}'.trim());
      if (!gezien.add(n.sleutel)) continue;
      final k = artiestSleutel(a);
      if ((perArtiest[k] ?? 0) >= kAiLijstPerArtiest) {
        teveel?.add(n);
        continue;
      }
      perArtiest[k] = (perArtiest[k] ?? 0) + 1;
      uit.add(n);
    }
    return uit;
  }

  final aantal = ((j['aantal'] as num?)?.toInt() ?? kAiLijstStandaard).clamp(1, kAiLijstHoogstens);
  final teveel = <LijstNummer>[];
  final nummers = lees(j['nummers'], teveel: teveel);
  final reserve = lees(j['reserve']);
  if (nummers.isEmpty) return null;
  // Meer dan gevraagd: de rest is reserve. Minder: zo blijft het.
  if (nummers.length > aantal) reserve.insertAll(0, nummers.sublist(aantal));
  return AiLijstVoorstel(
    naam: '${j['naam'] ?? ''}'.trim().isEmpty ? zin.trim() : '${j['naam']}'.trim(),
    zin: zin,
    aantal: aantal,
    minuten: ((j['minuten'] as num?)?.toInt() ?? 0).clamp(0, 24 * 60),
    hoeken: [
      for (final h in (j['hoeken'] is List ? j['hoeken'] as List : const []))
        if (h is Map && '${h['naam'] ?? ''}'.trim().isNotEmpty)
          (naam: '${h['naam']}'.trim(), aandeel: ((h['aandeel'] as num?)?.toInt() ?? 0).clamp(0, 100)),
    ],
    nummers: nummers.take(aantal).toList(),
    reserve: reserve,
  );
}

/// Na het natrekken: wat niemand kent, staat uit; van je eigen nummers blijven er hoogstens [kAiLijstEigenAandeel] van
/// de lijst aan — de rest gaat naar het einde van de reserve (Saber: "Vooral nieuw"). Een plek die vrijkomt, vult de
/// reserve aan met wat wél gevonden en nieuw is. Geeft terug hoeveel er vervangen werd.
int pasRegelsToe(AiLijstVoorstel v) {
  final maxEigen = (v.aantal * kAiLijstEigenAandeel).floor();
  var eigen = 0, vervangen = 0;
  for (var i = 0; i < v.nummers.length; i++) {
    final n = v.nummers[i];
    if (n.bron == LijstBron.nergens) n.aan = false;
    if (n.bron != LijstBron.eigen || !n.aan) continue;
    if (eigen < maxEigen) {
      eigen++;
      continue;
    }
    final nieuw = _volgendeUitReserve(v, nietEigen: true);
    if (nieuw == null) continue;
    v.reserve.add(n);
    v.nummers[i] = nieuw;
    vervangen++;
  }
  return vervangen;
}

/// Vult de lijst aan uit de reserve tot ze is wat je vroeg: de speelduur als de zin er een noemde, anders het aantal.
/// Nieuwe nummers eerst, dan pas wat je al hebt. Ze komen verspreid tussen de rest, zodat het einde van de opbouw het
/// einde blijft. Geeft terug hoeveel erbij kwamen.
///
/// Saber, 20-12-2026, vroeg een oudejaarslijst voor "zeker 7 uur" en kreeg 99 nummers van samen 6 u 9 min: de AI had 100
/// nummers geschat, eentje bestond niet, en niemand telde na.
int vulAan(AiLijstVoorstel v) {
  final van = v.nummers.length;
  while (v.actief.length < kAiLijstHoogstens && (v.minuten > 0 ? v.tekort > 0 : v.actief.length < v.aantal)) {
    final n = _volgendeUitReserve(v, nietEigen: true) ?? _volgendeUitReserve(v);
    if (n == null) break;
    v.nummers.add(n);
  }
  final erbij = v.nummers.sublist(van);
  v.nummers.removeRange(van, v.nummers.length);
  for (var k = erbij.length; k > 0; k--) {
    v.nummers.insert((van * k / (erbij.length + 1)).round(), erbij[k - 1]);
  }
  return erbij.length;
}

LijstNummer? _volgendeUitReserve(AiLijstVoorstel v, {bool nietEigen = false, String? hoek}) {
  final per = _perArtiest(v.actief);
  for (var i = 0; i < v.reserve.length; i++) {
    final r = v.reserve[i];
    if (r.bron == LijstBron.nergens) continue;
    if (nietEigen && r.bron == LijstBron.eigen) continue;
    if (hoek != null && r.hoek != hoek) continue;
    if ((per[artiestSleutel(r.artiest)] ?? 0) >= kAiLijstPerArtiest) continue;
    return v.reserve.removeAt(i)..aan = true;
  }
  return null;
}

Map<String, int> _perArtiest(Iterable<LijstNummer> l) {
  final m = <String, int>{};
  for (final n in l) {
    m[artiestSleutel(n.artiest)] = (m[artiestSleutel(n.artiest)] ?? 0) + 1;
  }
  return m;
}

/// ↻: vervang het nummer op plek [i] door het volgende uit de reserve, liefst uit dezelfde hoek. Het oude gaat achteraan
/// de reserve (zo kan hij terugkomen). Null als de reserve leeg is — dan vraagt de app de AI om meer.
LijstNummer? vervang(AiLijstVoorstel v, int i) {
  if (i < 0 || i >= v.nummers.length) return null;
  final oud = v.nummers[i];
  final nieuw = _volgendeUitReserve(v, hoek: oud.hoek, nietEigen: true) ?? _volgendeUitReserve(v, nietEigen: true);
  if (nieuw == null) return null;
  v.nummers[i] = nieuw;
  v.reserve.add(oud..aan = true);
  return nieuw;
}

/// De mix (ontwerp D): kies uit lijst en reserve samen [aantal] nummers volgens [aandelen] (hoek → gewicht), in de volgorde
/// van de opbouw, met hoogstens [kAiLijstPerArtiest] per artiest. Wat er in een hoek tekort is, vult de rest aan.
/// Niet-gevonden nummers doen niet mee.
List<LijstNummer> kiesMix(AiLijstVoorstel v, Map<String, int> aandelen, int aantal) {
  final pool = [
    for (final n in [...v.nummers, ...v.reserve])
      if (n.bron != LijstBron.nergens) n
  ];
  final som = aandelen.values.fold<int>(0, (a, b) => a + b);
  final doel = <String, int>{
    for (final e in aandelen.entries) e.key: som == 0 ? 0 : (aantal * e.value / som).round(),
  };
  final per = <String, int>{};
  final gekozen = <LijstNummer>{};
  bool past(LijstNummer n) => (per[artiestSleutel(n.artiest)] ?? 0) < kAiLijstPerArtiest;
  void neem(LijstNummer n) {
    gekozen.add(n);
    per[artiestSleutel(n.artiest)] = (per[artiestSleutel(n.artiest)] ?? 0) + 1;
  }

  final telHoek = <String, int>{};
  for (final n in pool) {
    if (gekozen.length >= aantal) break;
    final d = doel[n.hoek];
    if (d == null || (telHoek[n.hoek] ?? 0) >= d || !past(n)) continue;
    neem(n);
    telHoek[n.hoek] = (telHoek[n.hoek] ?? 0) + 1;
  }
  // Tekort in een hoek: aanvullen met wat er nog is, in de volgorde van de opbouw — eerst hoeken met een aandeel.
  for (final n in pool) {
    if (gekozen.length >= aantal) break;
    if (gekozen.contains(n) || !past(n) || (aandelen[n.hoek] ?? 1) == 0) continue;
    neem(n);
  }
  // Houd de volgorde van de opbouw: eerst wat al in de lijst stond, dan de reserve.
  return [for (final n in pool) if (gekozen.contains(n)) n];
}

/// Een nummer van de lijst landde (afspelen haalt het): de regel van [artiest] — [titel] krijgt [id], en is voortaan van
/// jou. Geeft terug of er een regel was. Op het liedje en niet de letterlijke titel ("X (Remastered)" is X).
bool regelGeland(AiLijstVoorstel v, String artiest, String titel, String id) {
  final s = LijstNummer(artiest: artiest, titel: titel).sleutel;
  for (final n in v.nummers) {
    if (n.sleutel != s) continue;
    n
      ..eigenId = id
      ..aan = true;
    if (n.bron == LijstBron.nergens || n.bron == LijstBron.bezig) n.bron = LijstBron.soulseek;
    return true;
  }
  return false;
}

/// De gedeelde id's van wat je al hebt in [v], in de volgorde van de lijst — voor `Playlist.trackIds`.
List<String> eigenIdsVan(AiLijstVoorstel v) => [for (final n in v.actief) if (n.eigenId case final id?) id];

/// Wat een zin om bij te sturen voorstelt: wat eruit gaat (plekken in [AiLijstVoorstel.nummers]) en wat erbij komt.
class Bijsturing {
  const Bijsturing({required this.weg, required this.erbij, this.naam});
  final List<int> weg;
  final List<LijstNummer> erbij;

  /// Een nieuwe naam, als de zin daarom vroeg of de lijst er echt anders door wordt.
  final String? naam;

  bool get leeg => weg.isEmpty && erbij.isEmpty;

  Map<String, dynamic> toJson() => {
        'weg': weg,
        'erbij': [for (final n in erbij) n.toJson()],
        if (naam != null) 'naam': naam,
      };

  static Bijsturing fromJson(Object? m) {
    if (m is! Map) return const Bijsturing(weg: [], erbij: []);
    return Bijsturing(
      weg: [for (final i in (m['weg'] is List ? m['weg'] as List : const [])) if (i is num) i.toInt()],
      erbij: [for (final x in (m['erbij'] is List ? m['erbij'] as List : const [])) ?LijstNummer.fromJson(x)],
      naam: m['naam'] is String && (m['naam'] as String).trim().isNotEmpty ? m['naam'] as String : null,
    );
  }
}

/// Het schema voor [bijsturenPrompt].
Map<String, dynamic> bijsturenSchema() {
  Map<String, dynamic> regel(bool metHoek) => {
        'type': 'object',
        'properties': {
          'artiest': {'type': 'string'},
          'titel': {'type': 'string'},
          if (metHoek) 'jaar': {'type': 'integer'},
          if (metHoek) 'hoek': {'type': 'string'},
        },
        'required': ['artiest', 'titel', if (metHoek) 'jaar', if (metHoek) 'hoek'],
        'additionalProperties': false,
      };
  return {
    'type': 'object',
    'properties': {
      'weg': {'type': 'array', 'items': regel(false)},
      'erbij': {'type': 'array', 'items': regel(true)},
      'naam': {'type': 'string', 'description': 'Leeg laten, tenzij de lijst echt een andere naam nodig heeft.'},
    },
    'required': ['weg', 'erbij', 'naam'],
    'additionalProperties': false,
  };
}

/// De vraag om bij te sturen: de lijst zoals hij nu is, en wat de luisteraar wil. Ook "meer zoals dit" is een zin.
String bijsturenPrompt(AiLijstVoorstel v, String zin) => '''
Iemand heeft een afspeellijst "${v.naam}" (gevraagd als: "${v.zin}"). Hij wil hem bijsturen: "$zin"

De lijst nu, in volgorde (artiest — titel [hoek]):
${[for (final n in v.actief) '- ${n.artiest} — ${n.titel} [${n.hoek}]'].join('\n')}

Hoeken: ${v.hoeken.map((h) => '${h.naam} (${h.aandeel}%)').join(', ')}
Nu ${v.actief.length} nummers, samen ${v.seconden ~/ 60} minuten. Vraagt de zin een speelduur, reken dan met 3,5 minuut per
nummer en rond naar boven af.

Zeg wat eruit moet ("weg", letterlijk zoals hierboven) en wat erbij komt ("erbij"). Alleen wat de zin vraagt: de rest
blijft. Wat erbij komt: alleen nummers die BESTAAN, met de titel zoals op de plaat, hoogstens $kAiLijstPerArtiest per
artiest in de hele lijst, niets wat er al in staat, en elk met een hoek (een bestaande, of een nieuwe als de zin
daarom vraagt). Vraagt de zin om meer nummers ("nog 20"), geef er zoveel.
''';

/// Leest het antwoord van [bijsturenPrompt] tegen [v]: wat weg moet, op plek; wat erbij komt, zonder dubbels en binnen
/// [kAiLijstPerArtiest].
Bijsturing leesBijsturing(Object? j, AiLijstVoorstel v) {
  if (j is! Map) return const Bijsturing(weg: [], erbij: []);
  final plek = <String, int>{for (var i = 0; i < v.nummers.length; i++) v.nummers[i].sleutel: i};
  final weg = <int>{};
  for (final x in (j['weg'] is List ? j['weg'] as List : const [])) {
    if (x is! Map) continue;
    final n = LijstNummer(artiest: '${x['artiest'] ?? ''}', titel: '${x['titel'] ?? ''}');
    final i = plek[n.sleutel];
    if (i != null && v.nummers[i].aan) weg.add(i);
  }
  final blijft = [for (var i = 0; i < v.nummers.length; i++) if (v.nummers[i].aan && !weg.contains(i)) v.nummers[i]];
  final per = _perArtiest(blijft);
  final al = {for (final n in blijft) n.sleutel};
  final erbij = <LijstNummer>[];
  for (final x in (j['erbij'] is List ? j['erbij'] as List : const [])) {
    if (x is! Map) continue;
    final a = '${x['artiest'] ?? ''}'.trim(), t = '${x['titel'] ?? ''}'.trim();
    if (a.isEmpty || t.isEmpty) continue;
    final n = LijstNummer(artiest: a, titel: t, jaar: (x['jaar'] as num?)?.toInt(), hoek: '${x['hoek'] ?? ''}'.trim());
    if (!al.add(n.sleutel)) continue;
    if ((per[artiestSleutel(a)] ?? 0) >= kAiLijstPerArtiest) continue;
    per[artiestSleutel(a)] = (per[artiestSleutel(a)] ?? 0) + 1;
    erbij.add(n);
  }
  final naam = '${j['naam'] ?? ''}'.trim();
  return Bijsturing(weg: weg.toList()..sort(), erbij: erbij, naam: naam.isEmpty ? null : naam);
}

/// Neemt [b] over in [v]: wat weg moet, gaat naar de reserve (het kan terugkomen); wat erbij komt, komt op de plek van
/// wat wegging en anders achteraan. Nieuwe hoeken komen bij de hoeken.
void neemBijsturingOver(AiLijstVoorstel v, Bijsturing b) {
  final vrij = [...b.weg];
  for (final i in b.weg) {
    v.reserve.add(v.nummers[i]);
  }
  final nieuw = [...b.erbij];
  // Op de vrijgekomen plekken, in volgorde; de rest achteraan.
  final uit = <LijstNummer>[];
  for (var i = 0; i < v.nummers.length; i++) {
    if (vrij.contains(i)) {
      if (nieuw.isNotEmpty) uit.add(nieuw.removeAt(0));
      continue;
    }
    uit.add(v.nummers[i]);
  }
  uit.addAll(nieuw);
  v.nummers
    ..clear()
    ..addAll(uit);
  for (final n in b.erbij) {
    if (n.hoek.isNotEmpty && !v.hoeken.any((h) => h.naam == n.hoek)) v.hoeken = [...v.hoeken, (naam: n.hoek, aandeel: 0)];
  }
  if (b.naam != null) v.naam = b.naam!;
  v.aantal = v.actief.length;
}
