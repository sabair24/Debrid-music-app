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

/// Het model dat een opdracht leest: een zin uit elkaar halen is geen denkwerk.
const String kOpdrachtModel = 'claude-haiku-5-5';

/// Ruim voor twintig nummers in één zin; een gewoon antwoord is zo'n zestig tekens lang.
const int kOpdrachtMaxTokens = 1500;

/// Meer dan dit leest niemand na.
const int kOpdrachtMaxItems = 25;

enum OpdrachtActie {
  download,

  /// Nog niet gebouwd: de app zegt dat, en doet niets.
  spelen,
  lijst,
  zone,

  /// Toch geen opdracht, maar een radio of een lijst.
  radio,
  afspeellijst,

  /// Wissen of instellen: nooit met een zin.
  verboden,
  onbekend,
}

enum OpdrachtWat { nummer, album, alles }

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
  const Opdracht(this.actie, [this.items = const []]);
  final OpdrachtActie actie;
  final List<OpdrachtItem> items;
}

/// Het antwoord dat het model moet geven.
Map<String, dynamic> opdrachtSchema() => {
      'type': 'object',
      'additionalProperties': false,
      'required': ['actie', 'items'],
      'properties': {
        'actie': {
          'type': 'string',
          'enum': ['download', 'spelen', 'lijst', 'zone', 'radio', 'afspeellijst', 'verboden', 'onbekend'],
        },
        'items': {
          'type': 'array',
          'items': {
            'type': 'object',
            'additionalProperties': false,
            'required': ['wat', 'artiest', 'genoemd', 'titel', 'versie', 'zeker'],
            'properties': {
              'wat': {
                'type': 'string',
                'enum': ['nummer', 'album', 'alles'],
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
- spelen: een nummer of album afspelen, "zet hierna …", "als volgende", achteraan de wachtrij, pauze, volgende, vorige.
- lijst: iets in een bestaande afspeellijst of verzameling zetten.
- zone: een speaker, kamer of het volume.
- radio: muziek vragen op sfeer, genre, jaren of "zoals X", zonder een bepaald nummer te noemen.
- afspeellijst: een nieuwe lijst laten samenstellen ("maak een lijst met …").
- verboden: iets wissen of een instelling veranderen.
- onbekend: iets anders.

items: elk nummer of album dat hij zelf bij naam noemt, apart. Bij radio, afspeellijst, zone en verboden altijd een lege lijst: bedenk zelf geen nummers.
- wat: "album" alleen als hij album, plaat, cd, lp of single-als-geheel zegt; "alles" als hij alles of alle nummers/albums van een artiest wil (titel leeg); anders "nummer".
- artiest: de officiële naam.
- genoemd: true als hij de artiest zelf noemt (ook verkeerd gespeld); false als jij hem erbij bedacht of leeg liet.
- titel: de officiële titel, zonder artiest en zonder versie.
- versie: de mix of uitvoering in zijn eigen woorden: remixer, "radio edit", "extended", "live", "12 inch", "akoestisch", "de lange versie", een duetpartner ("met Chris Stapleton"). Noemt hij er geen, laat dit leeg. Verzin er nooit een.
- zeker: false als je een naam niet herkent of moest raden.

Verbeter tikfouten en verkeerd verstane namen als je de artiest of het nummer kent ("fetles insomnia" = Faithless, Insomnia). Let op "van" en "by": "de todd terry mix van alane van wes" = artiest Wes, titel Alane, versie "todd terry mix".''';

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
      'system': kOpdrachtUitleg,
      'messages': [
        {'role': 'user', 'content': zin.trim()}
      ],
    };

/// Leest het antwoord. Dit is de grens: wat hier niet doorkomt, doet de app niet.
Opdracht leesOpdracht(Object? j) {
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

  final items = <OpdrachtItem>[];
  final gezien = <String>{};
  for (final x in (j['items'] is List ? j['items'] as List : const [])) {
    if (x is! Map) continue;
    final wat = OpdrachtWat.values.asNameMap()['${x['wat']}'] ?? OpdrachtWat.nummer;
    final item = OpdrachtItem(
        wat: wat,
        artiest: x['genoemd'] == false && wat != OpdrachtWat.alles ? '' : tekst(x['artiest']),
        gok: x['genoemd'] == false ? tekst(x['artiest']) : '',
        titel: wat == OpdrachtWat.alles ? '' : tekst(x['titel']),
        versie: tekst(x['versie']),
        zeker: x['zeker'] != false);
    if (wat == OpdrachtWat.alles ? item.artiest.isEmpty : item.titel.isEmpty) continue;
    if (!gezien.add('$item'.toLowerCase())) continue;
    items.add(item);
    if (items.length >= kOpdrachtMaxItems) break;
  }
  if (actie == OpdrachtActie.download && items.isEmpty) return const Opdracht(OpdrachtActie.onbekend);
  return Opdracht(actie, items);
}

/// Wat je met je zin wil, op de woorden — tot je zelf een andere kiest.
enum ZinSoort { opdracht, radio, lijst }

ZinSoort zinSoort(String zin) {
  if (_downloadVoorop.hasMatch(zin)) return ZinSoort.opdracht;
  if (zinVraagtLijst(zin)) return ZinSoort.lijst;
  return zinVraagtDownload(zin) ? ZinSoort.opdracht : ZinSoort.radio;
}

/// Woorden die vóór een opdracht mogen staan: "kan je voor mij even …".
const _aanloop = r'(?:hey|hé|hee|ok|oke|oké|please|alsjeblieft|aub|a\.u\.b\.|kan|kun|kunt|kunde|wil|wilt|wilde|zou|zoudt|mag|moet|je|'
    r'jij|ge|gij|u|ik|dat|eens|even|voor|mij|me|ons|nog|ook|nu|snel|can|could|would|you|i|we|want|need|to|just|graag|'
    r'debrid|music|app|,|\.|!)';

final _downloadVoorop = RegExp('^\\s*(?:$_aanloop\\s+)*(?:download|haal|get me|grab|fetch)\\b', caseSensitive: false);
final _downloadErgens = RegExp(
    r'\b(?:downloaden|downloade|gedownload|binnenhalen|binnen te halen|download)\b|\b(?:zet|steek)\b.+\bin (?:mijn|m.n|de) (?:bibliotheek|collectie)\b',
    caseSensitive: false);

/// Vraagt deze zin om iets binnen te halen? Dan staat in "Zeg wat je wil horen" Opdracht al aan, en niet Radio. Alleen
/// op de woorden, zonder het model: dit draait bij elke letter die je typt.
bool zinVraagtDownload(String zin) =>
    _downloadVoorop.hasMatch(zin) ||
    (_downloadErgens.hasMatch(zin) && !RegExp(r'\bradio\b', caseSensitive: false).hasMatch(zin));
