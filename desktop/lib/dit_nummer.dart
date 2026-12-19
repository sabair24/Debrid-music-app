/// "Maak een radio van dit liedje": welk liedje is "dit"?
///
/// Saber, 19-12-2026, terwijl Voodoo van Nunca speelde: *"ik vroeg een radio te maken van dit liedje … niet gelukt nam
/// Pop muziek ??"*. Door het woord "radio" ging de zin recht naar het model dat radio's samenstelt, en dat wist niet
/// wat er speelde. Nu leest de app "dit" zelf. Vraag je verder niets, dan is het dezelfde radio als "Radio vanaf hier"
/// — zonder model, dus meteen en gratis. Vraag je er iets bij ("maar rustiger"), dan krijgt het model de zin met de
/// naam van het nummer ingevuld.
library;

import 'vaste_opdracht.dart' show zinWoorden;

enum DitSoort { nummer, album, artiest, stijl }

/// Wat er nu speelt.
typedef DitSpeelt = ({String artiest, String titel, String album});

/// Een zin die over het spelende nummer gaat.
class DitZin {
  const DitZin._(this.zin, this._stukken, this.enkelRadio);
  final String zin;
  final List<({int van, int tot, DitSoort soort, String voor})> _stukken;

  /// Vraagt hij een radio van wat er speelt, en verder niets?
  final bool enkelRadio;

  /// Het laatste telt: "van deze artiest, nee van dit liedje".
  DitSoort get soort => _stukken.last.soort;

  /// Een manuele radio: jij kiest wat er gehaald wordt.
  bool get manueel => zinWoorden(zin).any(_manueel.contains);

  /// De zin met de naam van [nu] op de plaats van "dit liedje". [enkel]: alleen deze soorten.
  String ingevuld(DitSpeelt nu, {Set<DitSoort>? enkel}) {
    final nummer = '“${nu.titel}” van ${nu.artiest}';
    var uit = zin;
    for (final s in _stukken.reversed) {
      if (enkel != null && !enkel.contains(s.soort)) continue;
      final naam = switch (s.soort) {
        DitSoort.artiest => nu.artiest,
        DitSoort.album when nu.album.isNotEmpty => 'het album “${nu.album}” van ${nu.artiest}',
        DitSoort.stijl => 'de stijl van $nummer',
        _ => nummer,
      };
      uit = uit.replaceRange(s.van, s.tot, '${s.voor}$naam');
    }
    return uit;
  }
}

const _dit = '(?:dit|deze|dees|this)';

/// "Dat liedje" is pas wat er speelt als er niets meer achter komt: "dat liedje van Faithless" is een ander.
const _dat = '(?:dat|die|that)';
const _mooi = '(?:(?:eigenste|huidige|ene|mooie?|leuke?|toffe?|goeie|goede?|zalige?|schone?|nice|great|current) )?';
const _nr = '(?:nummer(?:tje)?|liedje|lied|song|track|plaat(?:je)?|single|hit|deuntje|tune|remix|mix|versie|version)';
const _album = '(?:album|cd|lp|elpee|ep)';
const _artiest = '(?:artiest|artieste|artist|zanger|zangeres|singer|groep|band|duo|dj|producer|rapper|gast|kerel)';
const _stijl = '(?:(?:soort|type|kind of|sort of) )?(?:muziekstijl|stijl|genre|sfeer|muziek|style|vibe|mood|music)';
const _speelt = '(?:(?:er|hier|nu|net|is|currently|momenteel|op dit moment) )*'
    '(?:speelt|draait|playing|bezig is|op ?staat|aan ?staat|aan het spelen is)'
    '(?: (?:nu|hier|now|right now|momenteel|op dit moment))?';
const _hoor = 'ik (?:(?:nu|net|hier) )*(?:hoor|beluister)';

/// "… dat nu speelt".
const _bij = '(?:,? (?:dat|die|wat|that|which) (?:$_speelt|$_hoor)|(?: that\'?s)? playing(?: now)?)';

/// Hier houdt het op, of er komt iets anders.
const _slot = r'(?=\s*(?:$|[.,!?;:]|(?:maar|en|met|uit|alleen|enkel|zonder|graag|aub|alsjeblieft|alstublieft|please|but|'
    r'and|with|without|only|nee|neen|no|sorry|euh|uh|eh|nu|now|een|a|dus|so|of|or|radio|maak|make|start|nummers|\d+)\b))';

RegExp _r(String s) => RegExp('(?<![\\p{L}\\p{N}])(?:$s)(?![\\p{L}\\p{N}])', caseSensitive: false, unicode: true);

final _vormen = [
  (DitSoort.album, _r('(?:$_dit|$_dat) $_mooi$_album')),
  (DitSoort.artiest, _r('$_dit $_mooi$_artiest')),
  (DitSoort.artiest, _r('$_dat $_mooi$_artiest$_slot')),
  (DitSoort.artiest, _r('(?<=(?:van|zoals|by|from|like) )(?:hem|haar|hen|hun|him|her|them)$_slot')),
  (DitSoort.stijl, _r('(?:$_dit|(?:de|het) ?zelfde|the same) $_stijl(?! (?:als|van|as|of|like)(?![\\p{L}\\p{N}]))')),
  (DitSoort.nummer, _r('$_dit $_mooi$_nr$_bij?')),
  (DitSoort.nummer, _r('(?:$_dat|het|de|the) $_mooi$_nr$_bij')),
  (DitSoort.nummer, _r('$_dat $_mooi$_nr$_slot')),
  (DitSoort.nummer, _r('wat (?:$_speelt|$_hoor)|what\'?s playing(?: now)?')),
  (DitSoort.nummer, _r('(?<=(?:van|zoals|op|als|like|of|from|on|rond|vanuit|vanaf|bij|around) )$_dit$_slot')),
  (DitSoort.nummer, _r('(?<=(?:zoals|als|like) )$_dat$_slot')),
  (DitSoort.nummer, _r('(?<=(?:van|vanaf|from) )(?:hier|here)$_slot')),
  (DitSoort.nummer, _r('hier(?:van|op|uit|rond|bij)$_slot')),
];

const _manueel = {'manueel', 'manuele', 'manual', 'handmatig', 'handmatige'};

/// Zonder zo'n woord is het geen vraag om een radio: "speel dit nummer nog eens".
const _alsDit = {
  'zoals', 'like', 'soortgelijk', 'soortgelijke', 'gelijkaardig', 'gelijkaardige', 'vergelijkbaar', 'vergelijkbare',
  'similar', 'lijkt', 'lijken', 'lijkend', 'past', 'passen', 'passend', 'passende', //
};

/// Wat er rond "een radio van dit liedje" mag staan. Elk ander woord is een wens erbij.
const _vulling = {
  'hey', 'he', 'hee', 'ok', 'oke', 'debrid', 'kan', 'kun', 'kunt', 'kunde', 'wil', 'wilt', 'wilde', 'zou', 'mag',
  'moet', 'je', 'ge', 'gij', 'u', 'ik', 'mij', 'me', 'ons', 'we', 'voor', 'eens', 'even', 'nu', 'maar', 'nog', 'dan',
  'graag', 'gewoon', 'aub', 'alsjeblieft', 'alstublieft', 'please', 'zet', 'zetten', 'doe', 'doen', 'maak', 'maken',
  'gemaakt', 'geef', 'laat', 'laten', 'horen', 'hoor', 'start', 'starten', 'begin', 'beginnen', 'speel', 'spelen',
  'afspelen', 'draai', 'draaien', 'radio', 'radiostation', 'radiozender', 'station', 'zender', 'nieuwe', 'nieuw', 'een',
  'de', 'het', 't', 'van', 'op', 'in', 'met', 'uit', 'rond', 'vanaf', 'vanuit', 'bij', 'als', 'basis', 'gebaseerd',
  'die', 'dat', 'wat', 'iets', 'er', 'te', 'om', 'en', 'of', 'dus', 'meer', 'andere', 'muziek', 'nummer', 'nummers',
  'liedje', 'liedjes', 'lied', 'lijkt', 'stijl', 'zelfde', 'dezelfde', 'hetzelfde', 'artiest', 'bedoel', 'bedoelde',
  'nee', 'neen', 'sorry', 'wacht', 'euh', 'uh', 'eh', 'can', 'could', 'you', 'would', 'i', 'want', 'to', 'a', 'an',
  'the', 'make', 'create', 'play', 'put', 'give', 'new', 'from', 'on', 'based', 'around', 'for', 'some', 'something', 'more',
  'music', 'song', 'songs', 'track', 'tracks', 'that', 'is', 'are', 'no', 'mean', 'just', 'now', 'it', 'so', //
};

/// Leest of [zin] over het spelende nummer gaat, of null. [nu]: wat er speelt, dan mag je de naam er ook bij zeggen
/// ("van dit liedje, dus Voodoo van Pat Krimson").
DitZin? leesDit(String zin, {DitSpeelt? nu}) {
  final namen = {if (nu != null) ...zinWoorden('${nu.artiest} ${nu.titel} ${nu.album}')};
  final stukken = <({int van, int tot, DitSoort soort, String voor})>[];
  for (final (soort, vorm) in _vormen) {
    for (final m in vorm.allMatches(zin)) {
      if (stukken.any((s) => m.start < s.tot && m.end > s.van)) continue;
      // "Dit liedje van Faithless" terwijl er iets anders speelt: dan noemt hij zelf wat hij wil.
      final erna = RegExp(r'^\s+(?:van|by)\s+(\S+)', caseSensitive: false).firstMatch(zin.substring(m.end));
      if (soort != DitSoort.artiest && erna != null && zinWoorden(erna[1]!).any((w) => !_naVan.contains(w))) {
        if (nu != null && !zinWoorden(erna[1]!).every(namen.contains)) continue;
      }
      final woord = m[0]!.toLowerCase();
      stukken.add((
        van: m.start,
        tot: m.end,
        soort: soort,
        voor: woord.startsWith('hier') && woord.length > 4 ? '${woord.substring(4)} ' : '',
      ));
    }
  }
  if (stukken.isEmpty) return null;
  stukken.sort((a, b) => a.van.compareTo(b.van));
  var rest = zin;
  for (final s in stukken.reversed) {
    rest = rest.replaceRange(s.van, s.tot, ' ');
  }
  final woorden = zinWoorden(rest);
  final soort = stukken.last.soort;
  final radio = woorden.contains('radio') ||
      woorden.contains('radiostation') ||
      woorden.contains('radiozender') ||
      woorden.any(_alsDit.contains) ||
      soort == DitSoort.stijl ||
      (soort == DitSoort.nummer && (woorden.contains('meer') || woorden.contains('more')));
  return DitZin._(
      zin,
      stukken,
      radio &&
          woorden.every(
              (w) => _vulling.contains(w) || _alsDit.contains(w) || _manueel.contains(w) || namen.contains(w)));
}

/// Na "dit liedje van" is dit nog geen artiest.
const _naVan = {'de', 'het', 'een', 'the', 'nu', 'hier', 'now', 'dit', 'deze'};

/// Vraagt deze zin een radio van wat er speelt, en verder niets?
bool vraagtRadioVanDit(String zin) => leesDit(zin)?.enkelRadio ?? false;
