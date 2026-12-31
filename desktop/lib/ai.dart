/// Eén vraag aan een taalmodel: van jouw zin naar een radio-opdracht.
///
/// Rauwe HTTP en geen SDK — voor Dart is er geen officiële Anthropic-bibliotheek, en `package:http`
/// staat hier al in. Het gaat om precies één aanroep, dus dat is geen gemis.
///
/// **Wat het model wél en niet doet** staat in `radioplan.dart`: het noemt artiesten, geen liedjes, en
/// alles wat het terugstuurt gaat door [leesRadioOpdracht] voordat er iets mee gebeurt. Die functie is
/// de enige grens — de API weigert getalgrenzen in een schema.
library;

import 'dart:convert';
import 'ai_lijst.dart';

import 'package:http/http.dart' as http;

import 'aanbevelingplan.dart';
import 'ontdekvraag.dart';
import 'opdracht.dart';
import 'radiobuurt.dart';
import 'radiolijst.dart';
import 'radiosmaak.dart';
import 'radioplan.dart';
import 'verzamelvraag.dart';

/// Het model. Klein werk, dus lage inspanning; zie [anthropicBody].
const String kRadioModel = 'claude-opus-5';

/// Ruim, en dat is nodig: denken staat standaard aan en die tekens tellen mee in `max_tokens`. Te
/// krap betekent `stop_reason: max_tokens` en een half antwoord dat niet te lezen valt.
///
/// Achtduizend en geen vierduizend: op 26-09-2026 kwam er een keer één nummer terug in plaats van 36
/// — zie `kMinModelNummers`. Een ruimere grens kost niets zolang hij niet gebruikt wordt.
const int kRadioMaxTokens = 8000;

/// Voor de verzamelvoorstellen (`verzamelvraag.dart`): het denken over een hele bibliotheek, en daarna tientallen
/// artiesten en correcties. Een afgebroken antwoord is niet te lezen, dus ruim.
///
/// Was 24.000. Hoe meer hoeken er al staan, hoe langer hij zoekt naar een nieuwe (8.039, 12.875, 15.089 …), en op
/// 26-12-2026 was het op: "te lang en werd afgebroken" — en dat betaal je toch. Een grens kost niets zolang je er onder
/// blijft; het antwoord stroomt binnen ([AiService._verstuurStroom]), want zo lang blijft een stille verbinding niet open.
const int kVerzamelMaxTokens = 64000;

/// De vraag zoals hij de deur uitgaat.
///
/// Apart en zuiver, zodat wat er verstuurd wordt na te kijken is zonder er een aanroep voor te doen.
/// Drie dingen die er bewust NIET in staan, elk goed voor een 400: `budget_tokens` (afgeschaft op dit
/// model), een assistent-bericht om het antwoord voor te bakken (mag niet samen met een schema), en
/// getalgrenzen in het schema zelf.
Map<String, dynamic> anthropicBody(String zin, {String smaak = ''}) => {
      'model': kRadioModel,
      'max_tokens': kRadioMaxTokens,
      'output_config': {
        // Dit is opzoekwerk en geen puzzel: een genre herkennen en veertig namen opnoemen. Hoge
        // inspanning kost hier alleen tijd en geld.
        'effort': 'low',
        'format': {'type': 'json_schema', 'schema': radioSchema()},
      },
      'messages': [
        {'role': 'user', 'content': '${radioPrompt(zin)}$smaak'}
      ],
    };

/// Het model voor vertalingen. Vertalen is geen denkwerk: het snelle model doet het in een paar
/// tellen en kost een fractie, en een beschrijving wordt per album maar één keer vertaald.
const String kVertaalModel = 'claude-haiku-5-5';

/// De vraag om een beschrijving van een plaat of artiest in het Nederlands te zetten.
///
/// Saber, 16-10-2026: "De beschrijving van een album is vaak Engels" — hij koos vertalen, één keer per
/// album bewaard. Namen, titels en jaartallen blijven staan; alleen de vertaling komt terug.
Map<String, dynamic> vertaalBody(String tekst) => {
      'model': kVertaalModel,
      'max_tokens': 2000,
      'system': 'Je vertaalt beschrijvingen van muziekalbums en artiesten naar vlot, natuurlijk '
          'Nederlands. Laat namen van artiesten, albums, nummers, labels en plaatsen staan zoals ze zijn, '
          'en ook jaartallen en hitlijstposities. Geef alleen de vertaling als platte tekst, zonder opmaak, inleiding of uitleg.',
      'messages': [
        {'role': 'user', 'content': tekst}
      ],
    };

/// De tekst uit een antwoord van de Messages-API, alle tekstblokken achter elkaar.
String tekstUitAntwoord(Object? antwoord) {
  if (antwoord is! Map) return '';
  final buf = StringBuffer();
  for (final blok in (antwoord['content'] is List ? antwoord['content'] as List : const [])) {
    if (blok is Map && blok['type'] == 'text' && blok['text'] is String) buf.write(blok['text'] as String);
  }
  return buf.toString().trim();
}

/// Haal de JSON uit een antwoord van de Messages-API.
///
/// Met een schema staat het antwoord gewoon in de tekstblokken; ze worden aan elkaar geplakt omdat
/// een lang antwoord over meer dan één blok kan lopen. Levert dat geen geldige JSON op, dan wordt er
/// nog één keer gekeken of er ergens een `{…}` in zit — een model dat toch een zin eromheen zet is
/// zeldzaam maar niet onmogelijk, en daarvoor een hele radio laten mislukken is zonde.
Object? jsonUitAntwoord(Object? antwoord) {
  if (antwoord is! Map) return null;
  final buf = StringBuffer();
  for (final blok in (antwoord['content'] is List ? antwoord['content'] as List : const [])) {
    if (blok is Map && blok['type'] == 'text' && blok['text'] is String) {
      buf.write(blok['text'] as String);
    }
  }
  final tekst = buf.toString().trim();
  if (tekst.isEmpty) return null;
  try {
    return jsonDecode(tekst);
  } catch (_) {/* hieronder nog één poging */}
  final open = tekst.indexOf('{');
  final dicht = tekst.lastIndexOf('}');
  if (open < 0 || dicht <= open) return null;
  try {
    return jsonDecode(tekst.substring(open, dicht + 1));
  } catch (_) {
    return null;
  }
}

/// De uitleg die de API zelf bij een fout meestuurt, of leeg.
String _reden(List<int> bytes) {
  try {
    final j = jsonDecode(utf8.decode(bytes));
    if (j is Map && j['error'] is Map) {
      final m = (j['error'] as Map)['message'];
      if (m is String && m.trim().isNotEmpty) return m.trim();
    }
  } catch (_) {/* geen JSON; dan is het getal alles wat er is */}
  return '';
}

/// Wat er misging, in gewone taal.
class AiFout implements Exception {
  const AiFout(this.uitleg);
  final String uitleg;
  @override
  String toString() => uitleg;
}

/// De vraag stellen.
class AiService {
  AiService(this.sleutelVan,
      {String Function()? werkruimteVan,
      http.Client? client,
      this.stilHoogstens = const Duration(minutes: 5),
      Future<void> Function(Duration)? rust})
      : _rust = rust ?? Future<void>.delayed,
        werkruimteVan = werkruimteVan ?? _geen,
        _http = client ?? http.Client();

  static String _geen() => '';

  /// De sleutel, als functie: hij komt uit de instellingen en die kunnen tijdens het draaien wijzigen.
  final String Function() sleutelVan;

  /// De werkruimte, als die nodig is. Zie `AppSettings.anthropicWorkspace`.
  final String Function() werkruimteVan;

  final http.Client _http;

  /// Even wachten als het taalmodel het te druk heeft; een toets wacht niet echt.
  final Future<void> Function(Duration) _rust;

  /// Zo lang mag een binnenstromend antwoord ([_verstuurStroom]) zwijgen voor de verbinding dood heet.
  final Duration stilHoogstens;

  bool get beschikbaar => sleutelVan().trim().isNotEmpty;

  /// Eén zin als opdracht, het ruwe antwoord van het goedkope model — voor `leesOpdracht` (opdracht.dart). Een toestel
  /// krijgt het zo door van de pc, en leest het zelf.
  Future<Object?> vraagOpdracht(String zin) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty) throw const AiFout('Vul eerst je Anthropic-sleutel in bij Instellingen.');
    if (zin.trim().isEmpty) throw const AiFout('Typ eerst wat je wil.');
    final uit = jsonUitAntwoord(await _verstuur(opdrachtBody(zin), sleutel, werkruimteVan().trim()));
    if (uit == null) throw const AiFout('Ik kon het antwoord niet lezen. Probeer het nog eens.');
    return uit;
  }

  /// Een beschrijving in het Nederlands. Gooit [AiFout] met een leesbare reden; zie [vertaalBody].
  Future<String> vertaalNaarNederlands(String tekst) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty) throw const AiFout('Er staat geen AI-sleutel in Instellingen.');
    final uit = tekstUitAntwoord(await _verstuur(vertaalBody(tekst), sleutel, werkruimteVan().trim()));
    if (uit.isEmpty) throw const AiFout('Het taalmodel gaf geen vertaling terug.');
    return uit;
  }

  /// Van een zin naar een opdracht. Gooit [AiFout] met een leesbare reden. [smaak]: jouw smaak, alleen voor wat de zin
  /// openlaat (`smaakZin`; Saber, 23-12-2026).
  Future<RadioOpdracht> maakRadioplan(String zin, {String smaak = ''}) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty) {
      throw const AiFout('Er staat geen AI-sleutel in Instellingen. Zonder die kan de app je zin niet '
          'omzetten in een radio.');
    }
    if (zin.trim().isEmpty) throw const AiFout('Typ eerst wat je wil horen.');
    final werkruimte = werkruimteVan().trim();

    final body = await _verstuur(anthropicBody(zin, smaak: smaak), sleutel, werkruimte);
    final opdracht = leesRadioOpdracht(jsonUitAntwoord(body));
    if (!opdracht.bruikbaar) {
      throw const AiFout('Ik heb er geen artiesten uit kunnen halen. Probeer het wat concreter — '
          'bijvoorbeeld "eurodance uit de jaren 90, 200 nummers".');
    }
    return opdracht;
  }

  /// Albums die bij een smaakprofiel passen, met een reden erbij.
  ///
  /// **Wat het model hier wél mag beslissen.** Het kiest wélke platen worden voorgesteld en waarom.
  /// Wat het NIET doet, is bewijzen dat ze bestaan: elk voorstel wordt daarna bij Deezer nageslagen
  /// door de aanroeper, en wat daar niet gevonden wordt valt weg. Dezelfde afspraak als bij de
  /// radio, en om dezelfde reden: een model dat een titel verzint doet dat overtuigend.
  ///
  /// Zonder sleutel komt hier een lege lijst uit en géén uitzondering. Dit is een rij op een
  /// startpagina, geen knop die iemand indrukte — er hoort dus niets te knallen als de sleutel niet
  /// is ingevuld; de rij blijft simpelweg weg.
  Future<List<AiVoorstel>> maakAanbevelingen(SmaakProfiel profiel) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty || profiel.leeg) return const [];
    final werkruimte = werkruimteVan().trim();
    final body = await _verstuur(
      {
        'model': kRadioModel,
        'max_tokens': kRadioMaxTokens,
        'output_config': {
          // Net als bij de radio: dit is opzoekwerk, geen puzzel. Hoge inspanning kost hier alleen
          // tijd en geld.
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': aanbevelingSchema()},
        },
        'messages': [
          {'role': 'user', 'content': aanbevelingPrompt(profiel)}
        ],
      },
      sleutel,
      werkruimte,
    );
    return leesVoorstellen(jsonUitAntwoord(body));
  }

  /// Nummers voor Ontdek bij een smaakprofiel (`ontdekvraag.dart`; Saber, 04-11-2026). Zelfde vorm en lage inspanning
  /// als [maakAanbevelingen]: opzoekwerk in wat het model al weet. Elk voorstel wordt daarna bij Deezer nageslagen.
  /// Zonder sleutel of profiel een lege lijst, geen uitzondering.
  Future<List<OntdekVoorstel>> maakOntdekLijst(OntdekProfiel profiel) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty || profiel.leeg) return const [];
    final body = await _verstuur(
      {
        'model': kRadioModel,
        'max_tokens': kRadioMaxTokens,
        'output_config': {
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': ontdekSchema()},
        },
        'messages': [
          {'role': 'user', 'content': ontdekPrompt(profiel)}
        ],
      },
      sleutel,
      werkruimteVan().trim(),
    );
    return leesOntdekVoorstellen(jsonUitAntwoord(body));
  }

  /// De buurt rond één nummer: wie er naast hoort die Deezer niet noemt.
  ///
  /// Zelfde vorm als [maakAanbevelingen] en om dezelfde reden lage inspanning: dit is opzoekwerk in
  /// wat het model al weet, geen puzzel. Zie `radiobuurt.dart` voor wat er gevraagd wordt en waarom
  /// er alleen artiesten gevraagd worden.
  ///
  /// Geen sleutel of een leeg profiel betekent een lege lijst, en de radio gaat gewoon door met wat
  /// Deezer geeft. Een radio die niet start omdat een taalmodel niet bereikbaar is, is een radio die
  /// stuk is.
  Future<List<Buurman>> maakRadiobuurt({
    required String artiest,
    String? titel,
    required SmaakProfiel profiel,
    List<String> deezerBuren = const [],
  }) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty || artiest.trim().isEmpty || profiel.leeg) return const [];
    final werkruimte = werkruimteVan().trim();
    final body = await _verstuur(
      {
        'model': kRadioModel,
        'max_tokens': kRadioMaxTokens,
        'output_config': {
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': buurtSchema()},
        },
        'messages': [
          {
            'role': 'user',
            'content': buurtPrompt(
                artiest: artiest, titel: titel, profiel: profiel, deezerBuren: deezerBuren)
          }
        ],
      },
      sleutel,
      werkruimte,
    );
    return leesBuurt(jsonUitAntwoord(body), zaadArtiest: artiest);
  }

  /// De NUMMERS die het model bij dit zaad zou draaien — zie `radiolijst.dart`.
  ///
  /// Zelfde vorm en om dezelfde reden lage inspanning als [maakRadiobuurt]. Geen sleutel is een lege
  /// lijst: dan is het de radio zoals hij was.
  Future<List<AiNummer>> maakRadiolijst({
    required String artiest,
    String? titel,
    int? jaar,
    List<String> stijlen = const [],
    String? genre,
    required SmaakProfiel profiel,
    Radiosmaak smaak = Radiosmaak.gemengd,
    List<String> alGekozen = const [],
    List<({String artiest, String titel})> pastNiet = const [],
    List<({String artiest, String titel})> pastWel = const [],
    void Function()? perAanroep,
    bool dieper = false,
    // Alleen voor wie het budget elders bijhoudt: de pc, voor een toestel (zie `pc_model.dart`).
    bool start = false,
    double? zaadBpm,
  }) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty || artiest.trim().isEmpty) return const [];
    // Twee keer als de eerste te weinig bruikbaars gaf, en dan de beste van de twee. Zie
    // [kMinModelNummers] — en [laatsteStop] voor het logboek, zodat de oorzaak de volgende keer
    // gemeten is en niet geraden.
    var beste = const <AiNummer>[];
    for (var poging = 0; poging < 2; poging++) {
      // Elke aanroep telt voor het budget, ook de tweede — zie `modelbudget.dart`.
      perAanroep?.call();
      final uit = await _radiolijstEenmaal(
          sleutel, artiest, titel, jaar, stijlen, genre, profiel, smaak, alGekozen, pastNiet, pastWel, dieper, zaadBpm);
      if (uit.length > beste.length) beste = uit;
      if (beste.length >= kMinModelNummers) break;
    }
    return beste;
  }

  /// Waarom het model de laatste keer ophield (`stop_reason`), of null. Voor het radiologboek.
  String? laatsteStop;

  Future<List<AiNummer>> _radiolijstEenmaal(
      String sleutel,
      String artiest,
      String? titel,
      int? jaar,
      List<String> stijlen,
      String? genre,
      SmaakProfiel profiel,
      Radiosmaak smaak,
      List<String> alGekozen,
      List<({String artiest, String titel})> pastNiet,
      List<({String artiest, String titel})> pastWel,
      bool dieper,
      double? zaadBpm) async {
    final body = await _verstuur(
      {
        'model': kRadioModel,
        'max_tokens': kRadioMaxTokens,
        'output_config': {
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': nummersSchema()},
        },
        'messages': [
          {
            'role': 'user',
            'content': nummersPrompt(
                artiest: artiest,
                titel: titel,
                jaar: jaar,
                stijlen: stijlen,
                genre: genre,
                profiel: profiel,
                smaak: smaak,
                alGekozen: alGekozen,
                pastNiet: pastNiet,
                pastWel: pastWel,
                dieper: dieper,
                zaadBpm: zaadBpm),
          }
        ],
      },
      sleutel,
      werkruimteVan().trim(),
    );
    laatsteStop = body is Map ? body['stop_reason']?.toString() : null;
    _meldGebruik('lijst', body);
    return leesNummers(jsonUitAntwoord(body));
  }

  /// Verzamelingen voorstellen uit je bibliotheek (`verzamelvraag.dart`; Saber, 21-11-2026: "gebruik ook ai om de genre te
  /// onderscheiden"). Gemiddelde inspanning en niet laag: dit is wél een puzzel — vocal jazz van crooners en soul
  /// onderscheiden, "kritisch en juist". En ruim de tijd: de hele bibliotheek gaat mee. Geeft de JSON van het antwoord;
  /// [leesVerzamelvoorstel] leest hem uit. Gooit [AiFout] met een leesbare reden.
  Future<Object?> vraagVerzamelvoorstel(String prompt) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty) throw const AiFout('Er staat geen AI-sleutel in Instellingen.');
    final body = await _verstuurStroom(
      {
        'model': kRadioModel,
        'max_tokens': kVerzamelMaxTokens,
        'output_config': {
          'effort': 'medium',
          'format': {'type': 'json_schema', 'schema': verzamelSchema()},
        },
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
      },
      sleutel,
      werkruimteVan().trim(),
      wacht: kVerzamelWacht,
    );
    _meldGebruik('verzamelvoorstel', body);
    if (body['stop_reason'] == 'max_tokens') {
      throw const AiFout('Het antwoord van het taalmodel was te lang en werd afgebroken. Meteen opnieuw proberen helpt '
          'meestal niet, en kost wel geld.');
    }
    return jsonUitAntwoord(body);
  }

  /// Een AI-afspeellijst uit een zin (ai_lijst.dart; Saber, 23-11-2026). Lage inspanning, zoals de radio: opzoekwerk in wat
  /// het model al weet; elk nummer wordt daarna nagetrokken. Ruim de tijd en de ruimte: 200 nummers en een reserve van
  /// honderd is een lang antwoord. [eigen]: een greep uit je bibliotheek, zodat hij vooral iets anders kiest. Gooit
  /// [AiFout] met een leesbare reden.
  ///
  /// Eerst een kort plan, dan pas nummers: een grote lijst gaat in stukken tegelijk (zie [kAiLijstInEenKeer]).
  Future<AiLijstVoorstel> maakAiLijst(String zin,
      {List<String> eigen = const [], String smaak = '', void Function(String)? spoor}) async {
    final sleutel = sleutelVan().trim(), werkruimte = werkruimteVan().trim();
    if (sleutel.isEmpty) throw const AiFout('Er staat geen AI-sleutel in Instellingen.');
    if (zin.trim().isEmpty) throw const AiFout('Typ eerst wat voor lijst je wil.');
    final klok = Stopwatch()..start();
    Future<Object?> vraag(String prompt, Map<String, dynamic> schema, int hoogstens, Duration wacht) async {
      final body = await _verstuur(_aiLijstVraag('$prompt$smaak', schema, hoogstens: hoogstens), sleutel, werkruimte, wacht: wacht);
      _meldGebruik('ai-lijst', body);
      _nietAfgebroken(body);
      return jsonUitAntwoord(body);
    }

    final plan = leesAiLijstPlan(
        await vraag(aiLijstPlanPrompt(zin), aiLijstPlanSchema(), kRadioMaxTokens, const Duration(minutes: 2)));
    final groot = plan != null && plan.aantal > kAiLijstInEenKeer;
    final v = groot
        ? await _lijstInStukken(zin, plan, vraag, eigen, klok)
        : leesAiLijst(
            await vraag(aiLijstPrompt(zin, eigen: eigen), aiLijstSchema(), kAiLijstMaxTokens, const Duration(minutes: 5)),
            zin: zin);
    if (v == null) {
      throw const AiFout('Ik kreeg geen nummers terug. Probeer het wat concreter — bijvoorbeeld "60 kerstliedjes, '
          'klassiek en modern".');
    }
    spoor?.call('ai-lijst "${v.naam}": ${v.nummers.length} van ${v.aantal} nummers en ${v.reserve.length} in reserve, '
        '${groot ? '${plan.stukken.length} stukken' : 'één antwoord'}, ${klok.elapsed.inSeconds} s');
    return v;
  }

  /// Een grote lijst, in stukken tegelijk ([kAiLijstTegelijk]). Een stuk dat mislukt, krijgt nog een kans; is het model te
  /// druk, dan na even wachten. Is er na acht minuten of door fouten maar een deel, dan telt wat er is, als dat minstens de
  /// helft is: het is betaald, en onder Bijsturen kan er meer bij.
  Future<AiLijstVoorstel?> _lijstInStukken(String zin, AiLijstPlan plan,
      Future<Object?> Function(String, Map<String, dynamic>, int, Duration) vraag, List<String> eigen, Stopwatch klok) async {
    const alles = Duration(minutes: 8), eenStuk = Duration(minutes: 3);
    final uit = List<Object?>.filled(plan.stukken.length, null);
    Object? fout;
    var volgende = 0;
    Future<void> werker() async {
      while (volgende < uit.length) {
        final i = volgende++;
        for (var poging = 1; poging <= 4 && uit[i] == null; poging++) {
          final nog = alles - klok.elapsed;
          if (nog <= Duration.zero) return;
          try {
            uit[i] = await vraag(aiLijstStukPrompt(zin, plan, i, eigen: eigen), aiLijstStukSchema(), kAiLijstStukTokens,
                nog < eenStuk ? nog : eenStuk);
          } on AiFout catch (e) {
            fout = e;
            if (e.uitleg != _teDruk && poging > 1) break;
            if (e.uitleg == _teDruk) await _rust(Duration(seconds: 10 * poging));
          }
        }
      }
    }

    await Future.wait([for (var k = 0; k < kAiLijstTegelijk; k++) werker()]);
    final v = weefStukken(plan, uit, zin: zin);
    if ((v?.nummers.length ?? 0) * 2 < plan.aantal && fout != null) throw fout!;
    return v;
  }

  /// Een AI-lijst bijsturen met een zin ("meer modern", "nog 20 zoals deze"); geeft eerst het verschil ([Bijsturing]).
  Future<Bijsturing> stuurAiLijstBij(AiLijstVoorstel v, String zin) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty) throw const AiFout('Er staat geen AI-sleutel in Instellingen.');
    if (zin.trim().isEmpty) throw const AiFout('Typ eerst wat er anders moet.');
    final body = await _verstuur(_aiLijstVraag(bijsturenPrompt(v, zin), bijsturenSchema()), sleutel, werkruimteVan().trim(),
        wacht: const Duration(minutes: 5));
    _meldGebruik('ai-lijst bijsturen', body);
    _nietAfgebroken(body);
    return leesBijsturing(jsonUitAntwoord(body), v);
  }

  Map<String, dynamic> _aiLijstVraag(String prompt, Map<String, dynamic> schema, {int hoogstens = kAiLijstMaxTokens}) => {
        'model': kRadioModel,
        'max_tokens': hoogstens,
        'output_config': {
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': schema},
        },
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
      };

  void _nietAfgebroken(Object? body) {
    if (body is Map && body['stop_reason'] == 'max_tokens') {
      throw const AiFout('Het antwoord van het taalmodel was te lang en werd afgebroken. Vraag minder nummers in één keer.');
    }
  }

  /// Hoeveel een vraag kostte (`usage` van de API), voor het radiologboek: `radio-model: lijst, 2140 in /
  /// 3880 uit tokens`. Gezet door wie het wil weten.
  void Function(String soort, int inTokens, int uitTokens)? bijGebruik;

  void _meldGebruik(String soort, Object? body) {
    final f = bijGebruik;
    if (f == null || body is! Map || body['usage'] is! Map) return;
    final u = body['usage'] as Map;
    final inT = u['input_tokens'], uitT = u['output_tokens'];
    f(soort, inT is int ? inT : 0, uitT is int ? uitT : 0);
  }

  /// Welke van [kandidaten] breken de sfeer van het zaad? De indexen (vanaf 0). Zie [sfeerPrompt].
  ///
  /// Zonder sleutel of zonder kandidaten een lege verzameling, en géén uitzondering: dan keurt de
  /// radio alleen op stijl en tijdvak, zoals voorheen.
  Future<Set<int>> weesSfeer({
    required String artiest,
    String? titel,
    int? jaar,
    List<String> stijlen = const [],
    required List<({String artiest, String titel})> kandidaten,
    List<({String artiest, String titel})> pastNiet = const [],
    List<({String artiest, String titel})> pastWel = const [],
    bool start = false,
    double? zaadBpm,
    List<double?> bpm = const [],
    bool gekozen = false,
  }) async {
    final sleutel = sleutelVan().trim();
    if (sleutel.isEmpty || kandidaten.isEmpty) return const {};
    final body = await _verstuur(
      {
        'model': kRadioModel,
        'max_tokens': kRadioMaxTokens,
        'output_config': {
          'effort': 'low',
          'format': {'type': 'json_schema', 'schema': sfeerSchema()},
        },
        'messages': [
          {
            'role': 'user',
            'content': sfeerPrompt(
                artiest: artiest,
                titel: titel,
                jaar: jaar,
                stijlen: stijlen,
                kandidaten: kandidaten,
                pastNiet: pastNiet,
                pastWel: pastWel,
                zaadBpm: zaadBpm,
                bpm: bpm,
                gekozen: gekozen),
          }
        ],
      },
      sleutel,
      werkruimteVan().trim(),
    );
    _meldGebruik('sfeer', body);
    return leesSfeer(jsonUitAntwoord(body), kandidaten.length);
  }

  /// Werkt deze sleutel? Eén klein verzoek, en een antwoord in gewone taal.
  ///
  /// **Waarom dit er is.** Saber op 12-09-2026, met een schermafdruk van de Console erbij: *"maar ik
  /// heb nog maar een nieuwe gemaakt net ????"*. De sleutel in de app eindigde op `UwAA`, de enige
  /// sleutel in zijn Console op `mgAA` — een oude, verwijderde sleutel dus, en Anthropic zei
  /// daarover niets anders dan `401 API key is invalid`. Dat verschil was alleen te zien door het
  /// bestand op schijf te vergelijken met de Console.
  ///
  /// Daarom noemt het antwoord hier ALTIJD de laatste vier tekens. Dat is genoeg om hem naast de
  /// Console te leggen en te zien of het dezelfde is, en te weinig om er iets mee te kunnen.
  Future<({bool ok, String reden})> proef() async {
    final sleutel = sleutelVan().trim();
    final staart = sleutel.length < 4 ? '' : ' (eindigt op …${sleutel.substring(sleutel.length - 4)})';
    if (sleutel.isEmpty) {
      return (ok: false, reden: 'Er staat nog geen sleutel in dit veld.');
    }
    if (!sleutel.startsWith('sk-ant-')) {
      return (
        ok: false,
        reden: 'Dit ziet er niet uit als een Anthropic-sleutel$staart — die beginnen met "sk-ant-".'
      );
    }
    try {
      await _verstuur(
        {
          'model': kRadioModel,
          'max_tokens': 16,
          'messages': [
            {'role': 'user', 'content': 'ok'}
          ],
        },
        sleutel,
        werkruimteVan().trim(),
      );
      return (ok: true, reden: 'Sleutel werkt$staart.');
    } on AiFout catch (e) {
      // De 401 krijgt zijn eigen zin, want "onjuiste sleutel" en "verwijderde sleutel" geven
      // allebei dezelfde fout en het verschil zit alleen in die laatste vier tekens.
      final onbekend = e.uitleg.contains('niet geaccepteerd');
      return (
        ok: false,
        reden: onbekend
            ? 'Anthropic kent deze sleutel niet$staart. Staat er in je Console een sleutel met '
                'een ANDER einde? Dan is dit een oude of verwijderde.'
            : '${e.uitleg}$staart'
      );
    } catch (e) {
      return (ok: false, reden: 'Kon het niet proberen: $e');
    }
  }

  /// Eén vraag aan de Messages-API, met alle antwoorden die fout kunnen gaan.
  ///
  /// **Apart, omdat deze foutmeldingen duur verdiend zijn.** Ze stonden in `maakRadioplan` en zijn
  /// stuk voor stuk het resultaat van een keer zoeken: de 400 die zijn reden meekreeg, de sleutel
  /// die aan een persoon hangt in plaats van aan een werkruimte, de weigering die als 200 met
  /// `stop_reason: refusal` binnenkomt. Ze een tweede keer overtypen betekent dat ze na de eerste
  /// verbetering uit elkaar gaan lopen.
  Future<Object?> _verstuur(Map<String, dynamic> vraag, String sleutel, String werkruimte,
      {Duration wacht = const Duration(seconds: 60)}) async {
    http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: _koppen(sleutel, werkruimte),
            body: jsonEncode(vraag),
          )
          .timeout(wacht);
    } catch (e) {
      throw AiFout('Kon het taalmodel niet bereiken: $e');
    }

    _keurStatus(res.statusCode, res.bodyBytes, werkruimte);

    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw const AiFout('Het antwoord van het taalmodel was niet te lezen.');
    }
    _keurWeigering(body);
    return body;
  }

  /// Zoals [_verstuur], maar het antwoord stroomt binnen (`stream: true`): voor een vraag waar het model minuten over
  /// nadenkt. Geeft dezelfde vorm terug — de tekst, de `stop_reason` en het verbruik — zonder wat het dacht. Nooit een
  /// half antwoord: zonder `message_stop` is het een fout.
  Future<Map<String, dynamic>> _verstuurStroom(Map<String, dynamic> vraag, String sleutel, String werkruimte,
      {required Duration wacht}) async {
    final klok = Stopwatch()..start();
    final tekst = StringBuffer();
    var inT = 0, uitT = 0, af = false;
    String? stop;
    try {
      final res = await _http
          .send(http.Request('POST', Uri.parse('https://api.anthropic.com/v1/messages'))
            ..headers.addAll(_koppen(sleutel, werkruimte))
            ..body = jsonEncode({...vraag, 'stream': true}))
          .timeout(stilHoogstens);
      if (res.statusCode != 200) {
        _keurStatus(res.statusCode, await res.stream.toBytes().timeout(stilHoogstens), werkruimte);
      }
      final regels = res.stream.timeout(stilHoogstens).transform(utf8.decoder).transform(const LineSplitter());
      await for (final regel in regels) {
        if (klok.elapsed > wacht) throw const AiFout('Het taalmodel deed er te lang over.');
        if (!regel.startsWith('data:')) continue;
        final d = jsonDecode(regel.substring(5)) as Map;
        switch (d['type']) {
          case 'message_start':
            inT = (((d['message'] as Map?)?['usage'] as Map?)?['input_tokens'] as int?) ?? 0;
          case 'content_block_delta':
            final stuk = d['delta'] as Map;
            if (stuk['type'] == 'text_delta') tekst.write(stuk['text']);
          case 'message_delta':
            stop = (d['delta'] as Map?)?['stop_reason'] as String? ?? stop;
            uitT = ((d['usage'] as Map?)?['output_tokens'] as int?) ?? uitT;
          case 'message_stop':
            af = true;
          case 'error':
            final fout = d['error'] as Map?;
            throw AiFout(fout?['type'] == 'overloaded_error'
                ? _teDruk
                : 'Het taalmodel brak het antwoord af. ${fout?['message'] ?? ''}'.trim());
        }
      }
    } on AiFout {
      rethrow;
    } catch (e) {
      throw AiFout('Kon het taalmodel niet bereiken: $e');
    }
    if (!af) throw const AiFout('Het antwoord van het taalmodel kwam niet helemaal binnen.');
    final body = {
      'content': [
        {'type': 'text', 'text': tekst.toString()}
      ],
      'stop_reason': stop,
      'usage': {'input_tokens': inT, 'output_tokens': uitT},
    };
    _keurWeigering(body);
    return body;
  }

  Map<String, String> _koppen(String sleutel, String werkruimte) => {
        'content-type': 'application/json',
        'x-api-key': sleutel,
        'anthropic-version': '2023-06-01',
        // Alleen als hij ingevuld is. Een sleutel die aan een werkruimte hangt heeft deze
        // kopregel niet nodig; een sleutel die aan een PERSOON hangt weigert zonder.
        if (werkruimte.isNotEmpty) 'anthropic-workspace-id': werkruimte,
      };

  static const _teDruk = 'Het taalmodel heeft het even te druk. Probeer het zo nog eens.';

  /// Alles behalve 200 wordt een [AiFout] met een leesbare reden.
  void _keurStatus(int status, List<int> bytes, String werkruimte) {
    if (status == 401 || status == 403) {
      throw const AiFout('Die AI-sleutel wordt niet geaccepteerd. Kijk hem na in Instellingen.');
    }
    if (status == 429) throw const AiFout(_teDruk);
    if (status != 200) {
      // MET de reden erbij. Dit stond er als kaal "antwoordde met 400", en dat is precies het
      // antwoord waar niemand iets mee kan: de API zegt er zelf bij wát er mis is met het verzoek —
      // een veld dat niet in `required` staat, een schema dat geweigerd wordt — en die zin werd hier
      // weggegooid. Een fout die je niet kunt lezen kost een uur zoeken.
      final reden = _reden(bytes);
      // Eén fout krijgt een eigen uitleg, want het is de enige waarbij je precies weet wat je moet
      // doen én waarbij de tekst van de API dat niet zegt in taal die je kunt volgen.
      if (reden.contains('workspace') && werkruimte.isEmpty) {
        throw const AiFout('Jouw AI-sleutel hangt aan je account in plaats van aan een werkruimte, '
            'en dan wil de dienst er een werkruimte-id bij. Vul dat in bij Instellingen, naast de '
            'sleutel — of maak in de console een gewone sleutel binnen een werkruimte aan; die heeft '
            'het niet nodig.');
      }
      throw AiFout('Het taalmodel antwoordde met $status. $reden'.trim());
    }
  }

  /// Een weigering levert een 200 op met `stop_reason: refusal`, en dan klopt het antwoord niet met
  /// het schema. Zonder deze regel zou dat als "ik snapte je zin niet" leiden.
  void _keurWeigering(Object? body) {
    if (body is Map && body['stop_reason'] == 'refusal') {
      throw const AiFout('Het taalmodel wilde hier niet op antwoorden. Probeer het anders te zeggen.');
    }
  }
}
