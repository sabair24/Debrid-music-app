/// Wat je in "Zeg wat je wil horen" typt of inspreekt, begrepen als opdracht: "download voor mij alane van wes".
///
/// Saber, 16-12-2026, kreeg op die zin een Afropop-radio van vijftig nummers: *"ik wil dat men app zulke acties
/// begrijpt … hij moet duidelijk verstaan welke mixen en zo ook … zo goedkoop mogelijk"*.
///
/// **Wie doet wat.** Het goedkoopste model ([kOpdrachtModel]) leest alleen: welke artiest, welke titel, welke mix, in
/// jouw woorden. Het beslist niet of die mix bestaat — dat zoekt de app op bij Deezer en iTunes
/// (`nummer_versies.dart`), zodat een verzonnen mix nooit gedownload kan worden. Een zin om een radio of een lijst gaat
/// zoals altijd naar het grote model.
///
/// Wissen en instellingen veranderen kan niet met een zin.
library;

import 'dart:convert';

import 'ai_lijst.dart' show zinVraagtLijst;
import 'dit_nummer.dart' show vraagtRadioVanDit;
import 'vaste_opdracht.dart' show VasteActie, leesVasteOpdracht, zinWoorden;

/// Het model dat een opdracht leest: een zin uit elkaar halen is geen denkwerk.
const String kOpdrachtModel = 'claude-haiku-5-5';

/// Ruim voor twintig nummers in één zin; een gewoon antwoord is zo'n zestig tekens lang.
const int kOpdrachtMaxTokens = 1500;

/// Meer dan dit leest niemand na.
const int kOpdrachtMaxItems = 25;

enum OpdrachtActie {
  download,
  spelen,

  /// Na het nummer dat nu speelt, of achteraan de wachtrij.
  hierna,
  achteraan,

  /// In een bestaande afspeellijst of verzameling ([Opdracht.lijst]).
  lijst,

  /// Een knop van de speler, het volume of een zone: zie [Opdracht.doe].
  bediening,

  /// Wat een pc van 3.9.811 zegt waar deze app "bediening" verwacht.
  zone,

  /// Toch geen opdracht, maar een radio of een lijst.
  radio,
  afspeellijst,

  /// Wissen of instellen: nooit met een zin.
  verboden,
  onbekend,
}

enum OpdrachtWat {
  nummer,
  album,

  /// Alles van [OpdrachtItem.artiest].
  alles,

  /// Je eigen bibliotheek, of het deel ervan in [OpdrachtItem.titel] ("jazz", "jaren 90").
  bibliotheek,

  /// Het nummer dat nu speelt: "zet dit in mijn lijst Feest".
  dit,
}

class OpdrachtItem {
  const OpdrachtItem(
      {this.wat = OpdrachtWat.nummer,
      this.artiest = '',
      this.titel = '',
      this.versie = '',
      this.zeker = true,
      this.gok = ''});
  final OpdrachtWat wat;

  /// Leeg als je geen artiest noemde: dan zoekt de app op van wie het is.
  final String artiest;

  /// De artiest die het model er zelf bij bedacht ("billie jean" → Michael Jackson). Enkel een wenk voor het opzoeken:
  /// op 17-12-2026 vulde het model er vier van de zeven keer toch een in terwijl de uitleg dat verbood.
  final String gok;
  final String titel;

  /// De mix in jouw woorden ("todd terry", "lange versie"), of leeg.
  final String versie;

  /// Het model twijfelt aan een naam (verkeerd verstaan, of iets wat het niet kent).
  final bool zeker;

  @override
  String toString() => '${wat.name}: $artiest — $titel${versie.isEmpty ? '' : ' [$versie]'}${zeker ? '' : ' ?'}';
}

class Opdracht {
  const Opdracht(this.actie,
      {this.items = const [],
      this.doe,
      this.getal,
      this.waar = const [],
      this.van = '',
      this.lijst = '',
      this.schud = false});
  final OpdrachtActie actie;
  final List<OpdrachtItem> items;

  /// Bij [OpdrachtActie.bediening]: welke knop.
  final VasteActie? doe;
  final int? getal;

  /// De zones die je noemde, in jouw woorden; [van]: waar de muziek nu speelt, als je dat zei.
  final List<String> waar;
  final String van;

  /// De afspeellijst of verzameling die je noemde.
  final String lijst;
  final bool schud;

  /// Voor het logboek.
  @override
  String toString() => [
        actie.name,
        if (doe != null) doe!.name,
        if (getal != null) '$getal',
        if (van.isNotEmpty) 'van $van',
        if (waar.isNotEmpty) '@${waar.join('+')}',
        if (lijst.isNotEmpty) 'lijst “$lijst”',
        if (schud) 'door elkaar',
        if (items.isNotEmpty) '{${items.join('; ')}}',
      ].join(' ');
}

/// De knoppen zoals het model ze noemt.
const _doeNamen = {
  'pauze': VasteActie.pauze,
  'verder': VasteActie.speel,
  'volgende': VasteActie.volgende,
  'vorige': VasteActie.vorige,
  'opnieuw': VasteActie.opnieuw,
  'zachter': VasteActie.zachter,
  'luider': VasteActie.luider,
  'volume': VasteActie.volume,
  'shuffle_aan': VasteActie.shuffleAan,
  'shuffle_uit': VasteActie.shuffleUit,
  'herhaal_nummer': VasteActie.herhaalNummer,
  'herhaal_alles': VasteActie.herhaalAlles,
  'herhaal_uit': VasteActie.herhaalUit,
  'favoriet': VasteActie.hart,
  'wat_speelt': VasteActie.watSpeelt,
  'verplaats': VasteActie.verplaats,
  'samen': VasteActie.samen,
  'los': VasteActie.los,
};

/// Het antwoord dat het model moet geven.
Map<String, dynamic> opdrachtSchema() => {
      'type': 'object',
      'additionalProperties': false,
      'required': ['actie', 'doe', 'getal', 'waar', 'van', 'lijst', 'schud', 'items'],
      'properties': {
        'actie': {
          'type': 'string',
          'enum': [
            'download', 'spelen', 'hierna', 'achteraan', 'lijst', 'bediening', 'radio', 'afspeellijst', 'verboden', //
            'onbekend',
          ],
        },
        'doe': {
          'type': 'string',
          'enum': ['', ..._doeNamen.keys],
        },
        'getal': {'type': 'integer'},
        'waar': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'van': {'type': 'string'},
        'lijst': {'type': 'string'},
        'schud': {'type': 'boolean'},
        'items': {
          'type': 'array',
          'items': {
            'type': 'object',
            'additionalProperties': false,
            'required': ['wat', 'artiest', 'genoemd', 'titel', 'versie', 'zeker'],
            'properties': {
              'wat': {
                'type': 'string',
                'enum': ['nummer', 'album', 'alles', 'bibliotheek', 'dit'],
              },
              'artiest': {'type': 'string'},
              'genoemd': {'type': 'boolean'},
              'titel': {'type': 'string'},
              'versie': {'type': 'string'},
              'zeker': {'type': 'boolean'},
            },
          },
        },
      },
    };

/// Wat het model vooraf weet. Kort: elke opdracht betaalt dit opnieuw.
const String kOpdrachtUitleg = '''
Je krijgt één zin die iemand tegen zijn muziekapp typt of inspreekt (Nederlands, Vlaams of Engels). Haal eruit wat hij wil. Antwoord alleen met de JSON.

actie:
- download: muziek downloaden, binnenhalen, "haal …", "get me …", in de bibliotheek zetten.
- spelen: een nummer, album, artiest, eigen lijst of zijn eigen bibliotheek nu afspelen of shuffelen, ook "zet … op", "ik wil … horen", "speel X en daarna Y" of enkel een titel met een artiest.
- hierna: iets na het huidige nummer zetten ("als volgende", "zet straks …"). achteraan: achteraan de wachtrij.
- lijst: iets toevoegen aan een bestaande afspeellijst of verzameling. Een eigen lijst of "mijn favorieten" afspelen is "spelen".
- bediening: een knop, het volume of een kamer, zonder een nummer, artiest, album of lijst te noemen ("dit op repeat", "wat harder", "op de helft"); vul altijd "doe" in.
- radio: muziek vragen op sfeer, genre, jaren of "zoals X" ("speel rustige jazz", "speel kerstliedjes"), of van een artiest met een voorwaarde (in het Frans, de rustige, uit de jaren 80). Ook enkel een genre of sfeer zonder werkwoord ("rustige jazz"). Nooit als hij muziek uit zijn eigen bibliotheek wil ("al mijn jazz"): dat is "spelen".
- afspeellijst: een nieuwe lijst laten samenstellen ("maak een lijst met …").
- verboden: iets wissen of een instelling veranderen.
- onbekend: iets anders, en ook alles wat pas later moet gebeuren ("stop na dit nummer", "over een uur").

doe (alleen bij bediening, anders ""): "verder" is weer laten spelen; "volgende" ook als hij dit niet wil horen of iets anders wil; "volume" alleen als hij een getal of een deel noemt, anders "zachter" of "luider"; "wat_speelt" als hij vraagt wat er speelt; "verplaats" is de muziek naar een andere kamer of een ander toestel brengen of meenemen; "samen" is kamers samen laten spelen ("ook in de hal"); "los" is een kamer uit de groep halen; "shuffle_aan" alleen als hij niet zegt wat er geschud moet worden.
getal: bij "volume" de stand van 0 tot 100, anders -1.
waar: elke kamer, speaker of elk toestel (gsm, pc, mac, tv, "hier") waar het moet gebeuren of naartoe moet, in zijn woorden zonder lidwoord; anders leeg. van: waar de muziek nu speelt, alleen als hij dat zegt.
lijst: de naam van de eigen afspeellijst of verzameling die hij noemt, anders "".
schud: true alleen als hij door elkaar, willekeurig of shuffle zegt.

items: elk nummer of album dat hij zelf bij naam noemt, apart. Bij radio, afspeellijst, bediening en verboden altijd een lege lijst: bedenk zelf geen nummers. Speelt hij een eigen lijst af, dan ook leeg.
- wat: "album" alleen als hij album, plaat, cd, lp of single-als-geheel zegt; "alles" als hij alles of alle nummers/albums van een artiest wil (titel leeg), ook bij "speel Madonna"; "dit" als hij het nummer bedoelt dat nu speelt ("dit", "this", alles leeg); anders "nummer". Enkel bij spelen of lijst: "bibliotheek" als hij zijn eigen muziek wil zonder een artiest te noemen ("mijn hele bib", "al mijn muziek", "alles wat ik heb", "my library"), met in titel het deel dat hij wil ("jazz", "jaren 90", "nieuwste", "nog nooit gehoord") of leeg.
- artiest: de officiële naam.
- genoemd: true als hij de artiest zelf noemt (ook verkeerd gespeld); false als jij hem erbij bedacht of leeg liet.
- titel: de officiële titel, zonder artiest en zonder versie. Ken je hem niet, schrijf hem dan over zoals hij er staat; laat nooit een woord weg.
- versie: de hele mix of uitvoering in zijn eigen woorden, met de naam van de remixer erbij ("stonebridge radio edit"): remixer, "radio edit", "extended", "live", "12 inch", "akoestisch", "de lange versie", een duetpartner ("met Chris Stapleton"). Noemt hij er geen, laat dit leeg. Verzin er nooit een.
- zeker: false als je een naam niet herkent of moest raden.

Verbeter tikfouten en verkeerd verstane namen als je de artiest of het nummer kent ("fetles insomnia" = Faithless, Insomnia). Bij "X van Y" of "X by Y" is X de titel en Y de artiest, ook als je ze geen van beide kent: "de todd terry mix van alane van wes" = artiest Wes, titel Alane, versie "todd terry mix".''';

/// Wat het model erbij krijgt als je de zin insprak (`Verstaan.voorModel`). Niet bij een getypte zin: daar ging het
/// model ervan twijfelen aan namen die gewoon juist staan (gemeten op 17-12-2026: "alane van wes").
const String kInspraakUitleg = '''

Staat er "(ingesproken …)" onder de zin, dan schreef een spraakherkenner hem op, en staan namen er soms op hun klank: "a lane van west" = Alane van Wes, "de wiekent" = The Weeknd. Kies per naam de lezing die een bestaande artiest of titel geeft, ook uit "ook verstaan als". Een naam uit "in de bibliotheek klinkt zo" neem je als hij past bij wat er gezegd is, en dan is zeker true; past er geen, laat ze dan weg. Een naam die zo al bestaat, laat je staan. Herken je niets, schrijf dan over wat er staat en zet zeker op false.''';

/// De vraag aan het model.
Map<String, dynamic> opdrachtBody(String zin) => {
      'model': kOpdrachtModel,
      'max_tokens': kOpdrachtMaxTokens,
      // Denken staat op dit model vanzelf aan en telt mee in de prijs; voor één zin ontleden is het niet nodig.
      'thinking': {'type': 'disabled'},
      'output_config': {
        'effort': 'low',
        'format': {'type': 'json_schema', 'schema': opdrachtSchema()},
      },
      'system': zin.contains('\n(ingesproken') ? '$kOpdrachtUitleg$kInspraakUitleg' : kOpdrachtUitleg,
      'messages': [
        {'role': 'user', 'content': zin.trim()}
      ],
    };

/// Het antwoord voor een app van vóór 3.9.817: die kent "bibliotheek" niet, en ging bij "al mijn jazz" een nummer
/// "jazz" halen. Zonder dat stuk doet hij wat hij altijd deed.
Object? zonderBibliotheek(Object? j) => j is! Map || j['items'] is! List
    ? j
    : {
        ...j,
        'items': [for (final x in j['items'] as List) if (x is! Map || x['wat'] != 'bibliotheek') x]
      };

/// Leest het antwoord. Dit is de grens: wat hier niet doorkomt, doet de app niet.
///
/// [getypt]: de zin zoals hij hem typte. Staan artiest en titel daar letterlijk in, dan telt de twijfel van het model
/// niet: dat kent een kleine naam soms niet ("alane van wes": de ene keer zeker, de andere keer niet), en of het nummer
/// bestaat zoekt de app zelf op. Niet bij een ingesproken zin: daar kan het woord zelf verkeerd verstaan zijn.
Opdracht leesOpdracht(Object? j, {String getypt = ''}) {
  if (j is String) {
    try {
      j = jsonDecode(j);
    } catch (_) {
      return const Opdracht(OpdrachtActie.onbekend);
    }
  }
  if (j is! Map) return const Opdracht(OpdrachtActie.onbekend);
  final actie = OpdrachtActie.values.asNameMap()['${j['actie']}'] ?? OpdrachtActie.onbekend;
  String tekst(Object? v) {
    final s = '${v ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 160 ? s.substring(0, 160) : s;
  }

  final zin = ' ${zinWoorden(getypt).join(' ')} ';
  bool staatEr(Object? v) => switch (zinWoorden(tekst(v)).join(' ')) { '' => false, final w => zin.contains(' $w ') };

  final items = <OpdrachtItem>[];
  final gezien = <String>{};
  for (final x in (j['items'] is List ? j['items'] as List : const [])) {
    if (x is! Map) continue;
    var wat = OpdrachtWat.values.asNameMap()['${x['wat']}'] ?? OpdrachtWat.nummer;
    // "Download het laatste album van Stromae": welke dat is, zie je op zijn pagina.
    if (wat == OpdrachtWat.album && actie == OpdrachtActie.download && tekst(x['titel']).isEmpty) {
      wat = OpdrachtWat.alles;
    }
    final item = OpdrachtItem(
        wat: wat,
        artiest: wat == OpdrachtWat.dit || (x['genoemd'] == false && wat != OpdrachtWat.alles) ? '' : tekst(x['artiest']),
        gok: x['genoemd'] == false ? tekst(x['artiest']) : '',
        titel: wat == OpdrachtWat.alles || wat == OpdrachtWat.dit ? '' : tekst(x['titel']),
        versie: tekst(x['versie']),
        zeker: x['zeker'] != false || (staatEr(x['artiest']) && staatEr(x['titel'])));
    if (switch (wat) {
      OpdrachtWat.alles => item.artiest.isEmpty,
      OpdrachtWat.dit => false,
      // Wat je al hebt, valt niet te downloaden.
      OpdrachtWat.bibliotheek => actie == OpdrachtActie.download,
      // "Speel het laatste album van Stromae": zonder titel is dat je nieuwste van hem.
      OpdrachtWat.album => item.titel.isEmpty && item.artiest.isEmpty,
      OpdrachtWat.nummer => item.titel.isEmpty,
    }) {
      continue;
    }
    if (!gezien.add('$item'.toLowerCase())) continue;
    items.add(item);
    if (items.length >= kOpdrachtMaxItems) break;
  }
  final doe = _doeNamen['${j['doe'] ?? ''}'];
  final getal = j['getal'] is num ? (j['getal'] as num).toInt() : -1;
  final waar = [
    for (final x in (j['waar'] is List ? j['waar'] as List : const []).take(8))
      if (tekst(x) case final w when w.isNotEmpty) w
  ];
  final lijst = tekst(j['lijst']);
  // "Speel wat muziek": gewoon weer laten spelen. En wat je in een lijst wil zonder het te noemen, is wat er nu speelt.
  if (actie == OpdrachtActie.spelen && items.isEmpty && lijst.isEmpty) {
    return Opdracht(OpdrachtActie.bediening, doe: VasteActie.speel, waar: waar);
  }
  // "Iets van Céline Dion in het Frans": dat zijn geen nummers bij naam, dat is een radio.
  if (actie == OpdrachtActie.spelen && items.any((i) => i.wat == OpdrachtWat.alles && i.versie.isNotEmpty)) {
    return const Opdracht(OpdrachtActie.radio);
  }
  if (actie == OpdrachtActie.lijst && items.isEmpty) items.add(const OpdrachtItem(wat: OpdrachtWat.dit));
  final kan = switch (actie) {
    OpdrachtActie.download => items.any((i) => i.wat != OpdrachtWat.dit),
    OpdrachtActie.spelen ||
    OpdrachtActie.hierna ||
    OpdrachtActie.achteraan =>
      items.isNotEmpty || lijst.isNotEmpty,
    OpdrachtActie.lijst => lijst.isNotEmpty,
    OpdrachtActie.bediening => doe != null && (doe != VasteActie.volume || (getal >= 0 && getal <= 100)),
    _ => true,
  };
  if (!kan) return const Opdracht(OpdrachtActie.onbekend);
  return Opdracht(actie,
      items: items,
      doe: doe,
      getal: getal < 0 ? null : getal,
      waar: waar,
      van: tekst(j['van']),
      lijst: lijst,
      schud: j['schud'] == true);
}

/// Wat je met je zin wil, op de woorden — tot je zelf een andere kiest.
enum ZinSoort {
  opdracht,
  radio,
  lijst,

  /// Niet te zien aan de woorden: het goedkope model beslist. Tot 17-12-2026 werd zo'n zin een radio, en dus ook "ik
  /// wil mijn hele bib shufflen" (Saber: *"dat hij het verschil kent tussen een doe actie en een radio of lijst"*).
  open,
}

/// [zones]: de woorden van je zones ([zoneWoorden]), zodat ook "kantoor zachter" een opdracht is.
ZinSoort zinSoort(String zin, {List<Set<String>> zones = const []}) {
  // "Speel meer van dit": dezelfde radio als "Radio vanaf hier".
  if (vraagtRadioVanDit(zin)) return ZinSoort.radio;
  if (_downloadVoorop.hasMatch(zin) || zinVraagtBediening(zin, zones: zones)) return ZinSoort.opdracht;
  if (zinVraagtLijst(zin)) return _eigenLijst.hasMatch(zin) ? ZinSoort.open : ZinSoort.lijst;
  if (zinVraagtDownload(zin)) return ZinSoort.opdracht;
  if (!klinktAlsRadio(zin)) return ZinSoort.open;
  // "Al mijn nummers van de jaren 90": dat zijn er die je hebt.
  return _vanMij.hasMatch(zin) && !zin.toLowerCase().contains('radio') ? ZinSoort.open : ZinSoort.radio;
}

const _bezit = r"(?:mijn|m'?n|men|my|deze|die|this|that)";

/// "Mijn lijst feest afspelen": die bestaat al, dat is geen nieuwe.
final _eigenLijst =
    RegExp('\\b$_bezit (?:[^ ]+ ){0,2}?(?:(?:afspeel|speel)?lijst(?:je)?|playlist)\\b', caseSensitive: false);
final _vanMij = RegExp('\\b(?:al|alle|all|uit|van|from|of) $_bezit\\b|\\b(?:bib|bieb|bibliotheek|library|collectie)\\b',
    caseSensitive: false);

/// Woorden die vóór een opdracht mogen staan: "kan je voor mij even …".
const _aanloop = r'(?:hey|hé|hee|ok|oke|oké|please|alsjeblieft|aub|a\.u\.b\.|kan|kun|kunt|kunde|wil|wilt|wilde|zou|zoudt|mag|moet|je|'
    r'jij|ge|gij|u|ik|dat|eens|even|voor|mij|me|ons|nog|ook|nu|snel|can|could|would|you|i|we|want|need|to|just|graag|'
    r'debrid|music|app|,|\.|!)';

final _bedienVoorop = RegExp(
    '^\\s*(?:$_aanloop\\s+)*(?:speel|speelt|play|draai|zet|steek|start|pauze|pauzeer|pause|stop|hervat|resume|'
    'volgende|vorige|next|previous|skip|zachter|stiller|luider|harder|louder|quieter|volume|shuff?el(?:en)?|shufflen?|'
    'schud(?:den)?|hussel(?:en)?|herhaal|'
    'repeat|verplaats|move|koppel|groepeer|voeg|add|queue|put|hart|like)\\b',
    caseSensitive: false);

/// Wat als een radio klinkt, ook al begint de zin met "speel": een tijdvak, een aantal, "zoals …", het woord radio
/// (maar niet "radio edit") — of als een nieuwe lijst.
final _klinktAlsRadio = RegExp(
    r"\bradio\b(?!\s*(?:edit|mix|version|versie|cut|remix))|\b(?:jaren|jaar|the)\s*'?\d0|\b(?:19|20)?\d0'?s\b|"
    r'\b(?:zoals|similar|lijkt op|in de stijl van)\b|\b\d+\s*(?:nummers|liedjes|songs|tracks)\b|'
    r'\been (?:nieuwe )?(?:afspeel|speel)?(?:lijst|playlist)\b(?! (?:van mij|die))',
    caseSensitive: false);

/// Klinkt deze zin duidelijk als een radio of een nieuwe lijst?
bool klinktAlsRadio(String zin) => _klinktAlsRadio.hasMatch(zin);

/// Vraagt deze zin om iets met de speler te doen: spelen, pauze, volume, een zone, iets in een lijst zetten?
bool zinVraagtBediening(String zin, {List<Set<String>> zones = const []}) =>
    leesVasteOpdracht(zin, zones: zones) != null ||
    (_bedienVoorop.hasMatch(zin) && !_klinktAlsRadio.hasMatch(zin));

final _downloadVoorop = RegExp('^\\s*(?:$_aanloop\\s+)*(?:download|haal|get me|grab|fetch)\\b', caseSensitive: false);
final _downloadErgens = RegExp(
    r'\b(?:downloaden|downloade|gedownload|binnenhalen|binnen te halen|download)\b|\b(?:zet|steek)\b.+\bin (?:mijn|m.n|de) (?:bibliotheek|collectie)\b',
    caseSensitive: false);

/// Vraagt deze zin om iets binnen te halen? Dan staat in "Zeg wat je wil horen" Opdracht al aan, en niet Radio. Alleen
/// op de woorden, zonder het model: dit draait bij elke letter die je typt.
bool zinVraagtDownload(String zin) =>
    _downloadVoorop.hasMatch(zin) ||
    (_downloadErgens.hasMatch(zin) && !RegExp(r'\bradio\b', caseSensitive: false).hasMatch(zin));
