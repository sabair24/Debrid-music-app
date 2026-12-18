/// Korte opdrachten die de app zelf begrijpt, meteen en gratis: "pauze", "volgende", "zet de badkamer wat stiller".
///
/// Alles wat hier niet precies past gaat naar het model (`opdracht.dart`). Daarom is dit streng: eerst de zone eruit,
/// dan de woorden die niets zeggen ("kan je … even … aub"), en wat overblijft moet een van de vaste vormen zijn.
/// "Stiller" is een opdracht, "Stiller van Novastar" niet.
library;

import 'radiokeuze.dart' show vouw;

enum VasteActie {
  pauze,
  speel,
  volgende,
  vorige,

  /// Dit nummer van voren af aan.
  opnieuw,
  zachter,
  luider,

  /// Op een stand, zie [VasteOpdracht.getal] (0–100).
  volume,
  shuffleAan,
  shuffleUit,
  herhaalNummer,
  herhaalAlles,
  herhaalUit,

  /// "Vind ik leuk".
  hart,

  /// "Welk nummer is dit?"
  watSpeelt,

  /// De muziek naar een andere zone.
  verplaats,

  /// Zones samen laten spelen, of een zone uit de groep.
  samen,
  los,

  /// Je hele bibliotheek door elkaar, zoals de knop "Shuffle alles".
  bibliotheek,
}

class VasteOpdracht {
  const VasteOpdracht(this.actie,
      {this.getal, this.zones = const [], this.van, this.overal = false, this.flink = false});
  final VasteActie actie;
  final int? getal;

  /// Welke uit de lijst met zones die je meegaf, op volgnummer en zoals je ze noemde. Leeg: je noemde er geen.
  /// Bij [VasteActie.verplaats] gaat de muziek naar al deze zones.
  final List<int> zones;

  /// Bij [VasteActie.verplaats]: waar de muziek vandaan komt, als je dat zei ("van de hal naar het kantoor").
  final int? van;

  /// "Pauze overal".
  final bool overal;

  /// "Een stuk stiller", "veel harder".
  final bool flink;

  @override
  String toString() => [
        actie.name,
        if (getal != null) '$getal',
        if (van != null) 'van $van',
        if (zones.isNotEmpty) '@${zones.join('+')}',
        if (overal) 'overal',
        if (flink) 'flink',
      ].join(' ');
}

/// Woorden die niets aan de opdracht toevoegen, in het Nederlands, Vlaams en Engels.
const _vulling = {
  'hey', 'he', 'hee', 'ok', 'oke', 'debrid', 'kan', 'kun', 'kunt', 'kunde', 'wil', 'wilt', 'zou', 'mag', 'moet',
  'je', 'ge', 'gij', 'u', 'ik', 'mij', 'me', 'ons', 'voor', 'eens', 'even', 'een', 'beetje', 'wat', 'iets', 'ietsje',
  'klein', 'stukje', 'nu', 'maar', 'nog', 'dan', 'graag', 'aub', 'alsjeblieft', 'alstublieft', 'please', 'zet',
  'zetten', 'doe', 'doen', 'maak', 'maken', 'de', 'het', 't', 'hem', 'die', 'dit', 'deze', 'muziek', 'geluid', 'op',
  'naar', 'tot', 'in', 'van', 'bij', 'can', 'could', 'you', 'would', 'the', 'it', 'this', 'music', 'sound', 'set',
  'turn', 'put', 'make', 'a', 'bit', 'little', 'to', 'at', 'on', 'my', 'mijn', 'now', 'just', 'procent', 'percent',
  'veel', 'stuk', 'flink', 'lot', 'much', 'terug', 'weer', 'again', 'liedje', 'lied', 'song', 'track', 'nummer',
  'afspelen', 'spelen',
};

/// Zo schrijf je shuffle, en zo verstaat de microfoon het.
const _schud = {
  'shuffle', 'shuffel', 'shufflen', 'shuffelen', 'shuffled', 'schuffel', 'schuffelen', 'sjoffel', 'sjoffelen', 'schud',
  'schudden', 'geschud', 'hussel', 'husselen', 'random', 'willekeurig', 'willekeurige', 'willekeurigs', //
};

/// Andere woorden voor hetzelfde.
const _zelfde = {
  'volgend': 'volgende', 'next': 'volgende', 'skip': 'volgende', 'overslaan': 'volgende', 'skippen': 'volgende',
  'vorig': 'vorige', 'previous': 'vorige', 'pause': 'pauze', 'pauzeer': 'pauze', 'pauzeren': 'pauze',
  'stop': 'pauze', 'stoppen': 'pauze', 'stil': 'pauze', 'play': 'speel', 'hervat': 'speel', 'hervatten': 'speel',
  'resume': 'speel', 'continue': 'speel', 'stiller': 'zachter', 'quieter': 'zachter', 'softer': 'zachter',
  'lager': 'zachter', 'omlaag': 'zachter', 'down': 'zachter', 'harder': 'luider', 'louder': 'luider',
  'hoger': 'luider', 'omhoog': 'luider', 'up': 'luider',
  'herhalen': 'herhaal', 'repeat': 'herhaal', 'herhaling': 'herhaal', 'off': 'uit', 'af': 'uit', 'all': 'alles',
  'alle': 'alles', 'one': 'een',
};

const _getallen = {
  'nul': 0, 'tien': 10, 'vijftien': 15, 'twintig': 20, 'vijfentwintig': 25, 'dertig': 30, 'vijfendertig': 35,
  'veertig': 40, 'vijfenveertig': 45, 'vijftig': 50, 'zestig': 60, 'zeventig': 70, 'tachtig': 80, 'negentig': 90,
  'honderd': 100, 'ten': 10, 'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70,
  'eighty': 80, 'ninety': 90, 'hundred': 100,
};

/// Wat er mag overblijven, met de woorden op alfabet.
final _vormen = {
  'pauze': VasteActie.pauze, 'uit': VasteActie.pauze, 'pauze radio': VasteActie.pauze, 'radio uit': VasteActie.pauze,
  'speel': VasteActie.speel, 'verder': VasteActie.speel,
  'speel verder': VasteActie.speel, 'door speel': VasteActie.speel, 'ga verder': VasteActie.speel,
  'aan': VasteActie.speel,
  'volgende': VasteActie.volgende, 'over sla': VasteActie.volgende, 'speel volgende': VasteActie.volgende,
  'ander': VasteActie.volgende, 'vorige': VasteActie.vorige, 'speel vorige': VasteActie.vorige,
  'opnieuw': VasteActie.opnieuw, 'begin opnieuw': VasteActie.opnieuw, 'opnieuw speel': VasteActie.opnieuw,
  'over start': VasteActie.opnieuw, 'replay': VasteActie.opnieuw, 'zachter': VasteActie.zachter,
  'volume zachter': VasteActie.zachter, 'luid minder': VasteActie.zachter, 'hard minder': VasteActie.zachter,
  'minder volume': VasteActie.zachter, 'luider': VasteActie.luider, 'luider volume': VasteActie.luider,
  'meer volume': VasteActie.luider, 'shuffle': VasteActie.shuffleAan, 'aan shuffle': VasteActie.shuffleAan,
  'door elkaar': VasteActie.shuffleAan, 'door elkaar speel': VasteActie.shuffleAan,
  'shuffle speel': VasteActie.shuffleAan,
  // "De muziek staat te luid"; "stil" is hierboven al "pauze" geworden.
  for (final s in ['', 'staat ', 'klinkt ']) ...{
    'luid ${s}te': VasteActie.zachter, 'hard ${s}te': VasteActie.zachter, 'pauze ${s}te': VasteActie.luider, //
  },
  'hard is te': VasteActie.zachter, 'is luid te': VasteActie.zachter, 'is pauze te': VasteActie.luider,
  'shuffle uit': VasteActie.shuffleUit, 'speel volgorde': VasteActie.shuffleUit,
  'geen shuffle': VasteActie.shuffleUit, 'pauze shuffle': VasteActie.shuffleUit, 'herhaal': VasteActie.herhaalNummer,
  'herhaal speel': VasteActie.herhaalNummer, 'alles herhaal': VasteActie.herhaalAlles,
  'herhaal lijst': VasteActie.herhaalAlles, 'herhaal wachtrij': VasteActie.herhaalAlles,
  'aan herhaal': VasteActie.herhaalAlles, 'herhaal uit': VasteActie.herhaalUit,
  'herhaal met pauze': VasteActie.herhaalUit, 'herhaal niet': VasteActie.herhaalUit,
  'herhaal meer niet': VasteActie.herhaalUit,
};

const _nr = '(?:nummer|liedje|lied|song|track)';

/// Zinnen waarin juist de kleine woorden tellen.
final _zinnen = {
  for (final e in const {
    VasteActie.speel: [
      '(?:zet|doe|speel|draai|leg) (?:(?:maar|eens|even|nog) )*(?:(?:wat|een) )?(?:muziek|muziekje|plaatje)'
          '(?: op| aan)?',
      '(?:play|put on) (?:some )?music|put (?:some )?music on',
    ],
    VasteActie.volgende: [
      '(?:(?:geef|speel|doe|zet) )?(?:me |mij )?(?:maar )?(?:iets|wat) anders(?: op)?', '(?:play )?something else',
    ],
    VasteActie.vorige: ['(?:ga |go )?(?:terug|back)', '(?:het |een )?$_nr terug'],
    VasteActie.opnieuw: [
      '(?:(?:speel|begin|start) )?(?:(?:dit|het|de) $_nr )?van (?:voor|voren|vooraf) (?:af )?aan',
      '(?:(?:speel|begin|start) )?(?:(?:dit|het|de) $_nr )?(?:vanaf het begin|from the (?:start|beginning))',
      '(?:(?:speel )?(?:dit|het) $_nr )?nog (?:een|1) keer',
      'nog eens',
    ],
    VasteActie.hart: [
      '(?:ik )?vind (?:ik )?(?:dit|het|deze)? ?(?:een )?(?:$_nr )?(?:wel )?(?:heel )?'
          '(?:leuk|goed|mooi|tof|schoon)(?: $_nr)?',
      '(?:i )?(?:like|love)(?: (?:this|it))?(?: $_nr)?',
      '(?:duim|duimpje) omhoog|thumbs up|(?:geef (?:het|dit) )?een hartje',
    ],
    VasteActie.watSpeelt: [
      '(?:wat|welk $_nr|welke muziek) (?:speelt|is|hoor ik|draait)(?: er| nu| hier| dit| dat)*(?: voor $_nr)?',
      "what(?:'?s| is)? (?:this|playing|that)(?: now| $_nr)?",
      '(?:what|which) $_nr is (?:this|that)',
      'who is (?:this|singing)|wie (?:is|zingt) (?:dit|dat|er|hier)',
    ],
  }.entries)
    e.key: [for (final v in e.value) RegExp('^(?:$v)\$')]
};

/// Je eigen muziek, en alles daarvan. Wat er nog bij mag staan: [_bijBib]. Elk ander woord maakt er iets anders van
/// ("alles van Queen", "al mijn jazz", "mijn hele lijst"), en dan leest het model de zin.
const _bib = {
  'bib', 'bieb', 'biep', 'bibliotheek', 'muziekbibliotheek', 'library', 'collectie', 'muziekcollectie', 'collection', //
};
const _alles = {'alles', 'everything', 'all'};

/// Wat er na "alles" mag komen: "speel alles wat ik heb", maar niet "speel All of Me" of "Alles wat ik wil".
final _naAlles = RegExp(
    '^(?:wat (?:ik (?:al |nu )?heb|er (?:is|in zit|in staat|op staat))|i (?:have|own)|door (?:elkaar|mekaar)|nu|maar|'
    'eens|even|graag|aub|please|te|af|op|in|on|the|de|${[..._schud, ..._speelWoord].join('|')})\\b');
const _alle = {
  'al', 'alle', 'all', 'hele', 'heel', 'gehele', 'ganse', 'volledige', 'complete', 'totale', 'whole', 'entire', //
};
const _mijn = {'mijn', "m'n", 'mn', 'men', 'my'};
const _muziek = {'muziek', 'music', 'nummers', 'liedjes', 'songs', 'tracks', 'platen'};
const _speelWoord = {
  'speel', 'spelen', 'afspelen', 'speelt', 'play', 'draai', 'draaien', 'start', 'starten', 'horen', 'hoor', 'hear',
  'luister', 'luisteren', 'beluisteren', 'listen', //
};
const _bijBib = {
  'hey', 'he', 'ok', 'oke', 'debrid', 'kan', 'kun', 'kunt', 'kunde', 'wil', 'wilt', 'wilde', 'zou', 'mag', 'moet', 'je',
  'ge', 'gij', 'u', 'ik', 'mij', 'me', 'ons', 'voor', 'eens', 'even', 'nu', 'maar', 'nog', 'dan', 'graag', 'gewoon',
  'aub', 'alsjeblieft', 'alstublieft', 'please', 'zet', 'zetten', 'doe', 'doen', 'laat', 'laten', 'ga', 'de', 'te',
  'om', 'op', 'in', 'van', 'uit', 'naar', 'wat', 'iets', 'er', 'is', 'zit', 'zitten', 'staat', 'staan', 'heb', 'eigen',
  'door', 'elkaar', 'mekaar', 'af', 'stand', 'can', 'could', 'you', 'would', 'i', 'have', 'own', 'the', 'of', 'to',
  'on', 'from', 'want', 'just', 'now', 'put', 'through', //
};

/// "Shuffle mijn hele bibliotheek", "ik wil men gehele bib shuffelen", "speel al mijn muziek door elkaar", "shuffle
/// alles". Saber, 17-12-2026, kreeg daar een radio op: *"dat moest hij eigenlijk verstaan als doe dit"*.
bool _vraagtBibliotheek(List<String> w) {
  final door = w.contains('door') && (w.contains('elkaar') || w.contains('mekaar'));
  final schud = door || w.any(_schud.contains);
  if (!schud && !w.any(_speelWoord.contains)) return false;
  final waar = w.indexWhere(_alles.contains);
  final erna = waar < 0 ? '' : w.sublist(waar + 1).join(' ');
  final alles = waar >= 0 && (erna.isEmpty || _naAlles.hasMatch(erna));
  final muziek = w.any(_muziek.contains) && (w.any(_alle.contains) || (schud && w.any(_mijn.contains)));
  if (!alles && !muziek && !w.any(_bib.contains)) return false;
  for (final (i, x) in w.indexed) {
    // "Uit mijn bib" mag, "shuffle uit" niet.
    if (x == 'uit') {
      final erna = i + 1 < w.length ? w[i + 1] : '';
      if (!_mijn.contains(erna) && !_bib.contains(erna) && !_alle.contains(erna) && erna != 'de') return false;
    } else if (x == 'door' && !door) {
      return false;
    } else if (![_bib, _alles, _alle, _mijn, _muziek, _speelWoord, _schud, _bijBib].any((s) => s.contains(x))) {
      return false;
    }
  }
  return true;
}

const _overal = {'overal', 'everywhere'};
const _flink = {'veel', 'stuk', 'flink', 'lot', 'much'};

final _tussen = RegExp(r"[^\p{L}\p{N}']+", unicode: true);

/// De woorden van een zin, gevouwen: "Zet 'm in de hal!" → zet, 'm, in, de, hal.
List<String> zinWoorden(String zin) => [for (final w in vouw(zin.toLowerCase()).split(_tussen)) if (w.isNotEmpty) w];

/// Leest een korte opdracht, of null als het er geen is. [zones]: de woorden van elke zone ([zoneWoorden]), dan mag er
/// ook een bij: "pauze in de hal", "kantoor op 30".
VasteOpdracht? leesVasteOpdracht(String zin, {List<Set<String>> zones = const []}) {
  // "Move the music to …" is geen Sonos Move.
  var woorden = zinWoorden(zin
      .replaceAll('%', ' procent ')
      .replaceFirstMapped(
          RegExp(r'\bmove (the music|music|it|this)\b', caseSensitive: false), (m) => 'verplaats ${m[1]}'));
  if (woorden.isEmpty || woorden.length > 14) return null;
  final plek = zonesInZin(woorden, zones);
  final heleZin = woorden;
  woorden = plek.rest;
  final overal = woorden.any(_overal.contains);
  woorden = [for (final w in woorden) if (!_overal.contains(w)) w];
  final flink = woorden.any(_flink.contains);
  VasteOpdracht uit(VasteActie a, [int? getal]) =>
      VasteOpdracht(a, getal: getal, zones: plek.zones, overal: overal, flink: flink);

  // De beleefdheid ervoor en erachter weg, voor de zinnen die op volgorde gelezen worden.
  const ervoor = {'hey', 'he', 'ok', 'oke', 'kan', 'kun', 'je', 'eens', 'even', 'debrid', 'please'};
  const erna = {'aub', 'alsjeblieft', 'alstublieft', 'please', 'graag', 'even', 'in', 'op', 'de'};
  var van = 0, tot = woorden.length;
  while (van < tot && ervoor.contains(woorden[van])) {
    van++;
  }
  while (tot > van && erna.contains(woorden[tot - 1])) {
    tot--;
  }
  final heel = woorden.sublist(van, tot).join(' ');
  for (final e in _zinnen.entries) {
    if (e.value.any((v) => v.hasMatch(heel))) return uit(e.key);
  }
  if (!overal && _vraagtBibliotheek(woorden)) return uit(VasteActie.bibliotheek);

  final getallen = <int>[];
  final kern = <String>[];
  for (final w in woorden) {
    final n = int.tryParse(w) ?? _getallen[w];
    if (n != null) {
      getallen.add(n);
    } else if (!_vulling.contains(w)) {
      kern.add(_schud.contains(w) ? 'shuffle' : _zelfde[w] ?? w);
    }
  }
  if (getallen.length == 1) {
    final n = getallen.single;
    const maat = {'volume', 'geluid', 'procent', 'percent', 'sound'};
    final overVolume = plek.zones.isNotEmpty || woorden.any(maat.contains);
    const mag = {'volume', 'zachter', 'luider'};
    return overVolume && n >= 0 && n <= 100 && kern.every(mag.contains) ? uit(VasteActie.volume, n) : null;
  }
  if (getallen.isNotEmpty) return null;
  final set = kern.toSet();
  if (plek.zones.isNotEmpty) {
    // "Speel dit in de hal": wat nu speelt, daar. In "op dit toestel" hoort "dit" bij het toestel.
    final dit = [
      for (final (i, w) in heleZin.indexed)
        if (_dit.contains(w) && !(i + 1 < heleZin.length && heleZin[i + 1] == 'toestel')) w
    ].isNotEmpty;
    switch (_zoneActie(set, woorden, dit: dit)) {
      case VasteActie.verplaats:
        final r = _vanEnNaar(heleZin, plek.zones, plek.begin);
        return r == null ? null : VasteOpdracht(VasteActie.verplaats, zones: r.naar, van: r.van, flink: flink);
      case final a?:
        return uit(a);
      case null:
        break;
    }
  }
  if (set.isEmpty) return null;
  final actie = _vormen[(set.toList()..sort()).join(' ')];
  return actie == null ? null : uit(actie);
}

/// "Zet de hal en het kantoor samen", "muziek naar de tv", "haal de hal uit de groep".
///
/// [dit]: de zin gaat over wat nu speelt ("speel dit in de hal").
VasteActie? _zoneActie(Set<String> kern, List<String> woorden, {required bool dit}) {
  const samen = {'samen', 'groepeer', 'groeperen', 'koppel', 'ook', 'erbij', 'together', 'group'};
  const los = {'los', 'apart', 'ontkoppel', 'ungroup', 'losmaken'};
  const weg = {'verplaats', 'verplaatsen', 'verhuis', 'breng', 'stuur', 'move', 'transfer', 'mee'};
  const erbij = {'speel', 'laat', 'laten', 'met', 'en', 'haal', 'voeg', 'toe', 'verder', 'and', 'with'};
  bool enkel(Set<String> mag) => kern.every((w) => mag.contains(w) || erbij.contains(w));
  if (kern.any(samen.contains)) return enkel(samen) ? VasteActie.samen : null;
  if (kern.any(los.contains) || (kern.contains('groep') && kern.contains('uit'))) {
    return enkel({...los, 'groep', 'uit'}) ? VasteActie.los : null;
  }
  if (kern.any(weg.contains)) return enkel(weg) ? VasteActie.verplaats : null;
  final heen = woorden.any(const {'naar', 'to'}.contains);
  final muziek = woorden.any(const {'muziek', 'music', 'geluid'}.contains);
  if ((heen || muziek) && kern.every(const {'speel', 'haal', 'verder', 'en'}.contains)) {
    // "Speel de muziek verder" zonder "naar" is gewoon weer laten spelen.
    if (heen || !kern.contains('verder')) return VasteActie.verplaats;
  }
  // Tot 18-12-2026 was "speel dit in de hal" een druk op play in de hal: daar speelde dan iets anders, of niets.
  if (dit && kern.every(const {'speel', 'verder', 'en', 'aan', 'laat'}.contains)) return VasteActie.verplaats;
  return null;
}

const _dit = {'dit', 'deze', 'this'};

/// Bij het verplaatsen: welke zone geeft de muziek ("van de hal"), en welke krijgen ze ("naar de hal en het kantoor")?
/// Null als dat niet duidelijk is.
///
/// Het woordje ervoor telt. Na "en" of een komma is het zoals bij de zone ervoor. Staat er geen ("verplaats de hal naar
/// het kantoor"), dan is het waar ze vandaan komt, als er verderop wel een "naar" staat.
({int? van, List<int> naar})? _vanEnNaar(List<String> w, List<int> zones, List<int> begin) {
  const lid = {'de', 'het', 'een', 'mijn', "m'n", 'mn', 'men', 'the', 'my'};
  const heen = {'naar', 'to'}, uit = {'van', 'vanuit', 'uit', 'from'}, in_ = {'in', 'op', 'bij', 'on', 'at'};
  const hier = {'hier', 'hierheen', 'here'};
  final rol = <String>[];
  for (var k = 0; k < zones.length; k++) {
    // Het begin kan al bij "en" of "in" liggen ("de hal en"): eerst naar het woord van de zone zelf.
    var i = begin[k];
    while (i + 1 < w.length && _nietEenZone.contains(w[i])) {
      i++;
    }
    final zelf = w[i];
    do {
      i--;
    } while (i >= 0 && lid.contains(w[i]));
    final voor = i < 0 ? '' : w[i];
    final keten = voor == 'en' || voor == 'and' || (k > 0 && i >= begin[k - 1] && !hier.contains(zelf));
    rol.add(uit.contains(voor)
        ? 'van'
        : heen.contains(voor) || (hier.contains(zelf) && !keten)
            ? 'naar'
            : in_.contains(voor)
                ? 'in'
                : keten && k > 0
                    ? rol.last
                    : '');
  }
  final heeftNaar = rol.contains('naar');
  final van = [for (final (k, z) in zones.indexed) if (rol[k] == 'van' || (rol[k].isEmpty && heeftNaar)) z];
  final naar = [for (final z in zones) if (!van.contains(z)) z];
  return van.length > 1 || naar.isEmpty ? null : (van: van.firstOrNull, naar: naar);
}

/// Welke zones noemt deze zin, en wat blijft er over? "Zet de hal en het kantoor samen" → hal, kantoor.
///
/// Een zone mag bij haar naam genoemd worden, bij een stuk ervan ("de Move" voor Sonos Move) of bij wat ze is: "de
/// KEF" heet bij haar fabriek "LS50 Wireless II-1729d" en "mijn Mac" "macbookprosaber.local". Past een woord op twee
/// zones, dan telt het niet.
///
/// `begin`: waar elke zone in de zin begint.
({List<int> zones, List<int> begin, List<String> rest}) zonesInZin(List<String> woorden, List<Set<String>> zones) {
  if (zones.isEmpty) return (zones: const [], begin: const [], rest: woorden);
  final weg = <int>{};
  final plek = <int, int>{};
  // De langste stukken eerst: "sonos move" vóór "sonos".
  for (var lengte = 3; lengte >= 1; lengte--) {
    for (var i = 0; i + lengte <= woorden.length; i++) {
      if ([for (var k = i; k < i + lengte; k++) k].any(weg.contains)) continue;
      final stuk = woorden.sublist(i, i + lengte);
      if (stuk.every(_nietEenZone.contains)) continue;
      final past = [
        for (var z = 0; z < zones.length; z++)
          if (stuk.every((w) => _nietEenZone.contains(w) ? lengte > 1 : zones[z].contains(w))) z
      ];
      if (past.length != 1) continue;
      plek.putIfAbsent(past.single, () => i);
      weg.addAll([for (var k = i; k < i + lengte; k++) k]);
    }
  }
  if (plek.isEmpty) return (zones: const [], begin: const [], rest: woorden);
  final uit = plek.keys.toList()..sort((a, b) => plek[a]!.compareTo(plek[b]!));
  return (
    zones: uit,
    begin: [for (final z in uit) plek[z]!],
    rest: [for (var i = 0; i < woorden.length; i++) if (!weg.contains(i)) woorden[i]],
  );
}

/// Woorden die in een zin staan zonder dat je een zone bedoelt, ook al heet er een zo.
const _nietEenZone = {
  'in', 'de', 'het', 'een', 'op', 'en', 'the', 'my', 'mijn', 'and', 'saber', 'ii', 'local', 'wireless', //
};

/// Andere woorden voor een kamer of speaker.
const _bijnamen = {
  'woonkamer': {'living', 'zitkamer', 'salon', 'livingroom'}, 'keuken': {'kitchen'}, 'slaapkamer': {'bedroom'},
  'badkamer': {'bathroom'}, 'kantoor': {'office', 'bureau'}, 'hal': {'gang', 'hallway', 'inkom'},
  'tuin': {'garden', 'terras'}, 'zolder': {'attic'}, 'kelder': {'basement'}, 'ls50': {'kef'},
  'amp': {'versterker', 'amplifier'},
};

/// En voor een soort toestel, zoals `ZoneSoort` heet.
const _soorten = {
  'pc': {'pc', 'computer', 'desktop'},
  'gsm': {'gsm', 'telefoon', 'smartphone', 'phone', 'iphone'},
  'tablet': {'tablet', 'ipad'},
  'mac': {'mac', 'macbook', 'laptop'},
  'tv': {'tv', 'televisie', 'shield', 'television'},
};

/// De woorden waarop een zone herkend wordt: haar naam, wat ze is, en "hier" voor dit toestel zelf.
Set<String> zoneWoorden(String naam, {String soort = '', bool hier = false}) {
  final w = zinWoorden(naam);
  return {
    ...w,
    for (final x in w) ...?_bijnamen[x],
    ...?_soorten[soort],
    if (hier) ...const {'hier', 'hierheen', 'here', 'toestel'},
  };
}
