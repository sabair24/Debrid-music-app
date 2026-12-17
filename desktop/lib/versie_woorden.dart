/// De woorden waarmee een versie van een nummer zich noemt: "Todd Terry's Club Remix (Full Version)".
///
/// Gedeeld door `nummer_versies.dart` (welke versies bestaan er, welke bedoel je) en `versie_zeef.dart` (welk bestand
/// op Soulseek is die versie), zodat beide hetzelfde onder "extended" en "Todd Terry" verstaan.
library;

import 'radiokeuze.dart' show vouw;

final _haakjes = RegExp(r'[\(\[]([^\)\]\(\[]*)');
final _gast = RegExp(r'^\s*(?:duet\s+)?(?:feat\.?|ft\.?|featuring|with|met)\s+(.+)$', caseSensitive: false);

/// Een gast achter de titel, zonder haakjes: "Alors on danse feat. Kanye West".
final _gastLos = RegExp(r'\s(?:feat\.?|ft\.?|featuring)\s+([^\(\[]+)', caseSensitive: false);

/// Wat over de heruitgave gaat en niet over de versie: "2024 Remaster", "Remastered 2011".
final _remaster = RegExp(r'[;,/\-–]?\s*\b(?:\d{4}\s+)?(?:digital(?:ly)?\s+)?remaster(?:ed)?\b(?:\s+\d{4})?(?:\s+version)?',
    caseSensitive: false);

/// De gewone plaatopname onder een andere naam.
final _nepmerk = RegExp(
    r"^(?:the\s+)?(?:original|album|main|lp|standard|explicit|clean|stereo|mono|us|uk|original album|original single)?\s*"
    r'(?:version|versie|mix|recording)?$',
    caseSensitive: false);

/// Staat er tussen deze haakjes een versie, of hoort het bij de titel ("Sweet Dreams (Are Made of This)")?
final versieWoord = RegExp(
    r"\b(re-?mix(?:es|ed)?|rmx|mix|mixed|edit|version|versie|dub|live|instrumental|instrumentaal|a\s?cap+ell?a|acoustic|"
    r"akoestisch|unplugged|extended|club|radio|bootleg|re-?work(?:ed)?|vip|demo|session|sessions|12\s?(?:''|inch)|"
    r"7\s?(?:''|inch)|reprise|orchestral|symphonic|anthem|flip|re-?edit|refix|medley|outtake|sped up|slowed|"
    r'nightcore|re-?recorded|piano|strings|concert)\b|(?:12|7)"',
    caseSensitive: false);

String rechteTekens(String s) => s.replaceAll(RegExp('[“”„″]'), '"').replaceAll(RegExp('[‘’´`]'), "'");

/// De versie en de gast uit een titel, los van elkaar. [rest]: wat er nog tussen haakjes staat en geen van beide is —
/// een ondertitel ("Are Made of This") of een versie die zichzelf niet zo noemt ("Tee's Beat").
({String merk, String gast, String rest}) versieUitTitel(String titel) {
  final t = rechteTekens(titel);
  final merken = <String>[], gasten = <String>[], rest = <String>[];
  void gast(String ruw) {
    final g = ruw.trim();
    if (g.isNotEmpty && !gasten.any((x) => vouw(x.toLowerCase()) == vouw(g.toLowerCase()))) gasten.add(g);
  }

  void deel(String ruw) {
    var d = ruw.trim();
    if (d.isEmpty) return;
    final g = _gast.firstMatch(d);
    // "(with X Remix)" is een remix, geen gast.
    if (g != null && !versieWoord.hasMatch(d)) {
      gast(g.group(1)!);
      return;
    }
    d = d.replaceAll(_remaster, '').replaceAll(RegExp(r'^[\s;,/\-–]+|[\s;,/\-–]+$'), '').trim();
    if (d.isEmpty || _nepmerk.hasMatch(d)) return;
    final bij = versieWoord.hasMatch(d) ? merken : rest;
    if (!bij.contains(d)) bij.add(d);
  }

  for (final m in _haakjes.allMatches(t)) {
    deel(m.group(1) ?? '');
  }
  final kaal = t.replaceAll(RegExp(r'[\(\[].*$'), '');
  final streep = kaal.indexOf(' - ');
  if (streep > 0) deel(kaal.substring(streep + 3));
  final los = _gastLos.firstMatch(t);
  if (los != null) gast(los.group(1)!);
  return (merk: merken.join(' · '), gast: gasten.join(', '), rest: rest.join(' · '));
}

/// Woorden die niets onderscheiden: elke versie is er een, en van wie hij is zegt de naam zelf.
const kZwakkeVersiewoorden = {
  'version', 'versie', 'mix', 'remix', 'rmx', 'remixes', 'remixed', 'edit', 'the', 'de', 'het', 'een', 'a', 'an', 'van',
  'by', 'door', 'met', 'with', 'feat', 'ft', 'featuring', 'and', 'en', 'of', 'in', 'op', 's', 'die', 'uitvoering',
};

/// Dezelfde versie, anders gezegd — ook in het Nederlands.
const _zelfde = {
  'lang': 'extended', 'lange': 'extended', 'langere': 'extended', 'long': 'extended', 'full': 'extended', 'maxi': 'extended',
  'volledige': 'extended', '12': 'extended', '12inch': 'extended', 'kort': 'short', 'korte': 'short', 'single': 'short',
  '7': 'short', '7inch': 'short', 'instrumentaal': 'instrumental', 'instrumentale': 'instrumental',
  'akoestisch': 'acoustic', 'akoestische': 'acoustic', 'unplugged': 'acoustic', 'acapella': 'acappella',
  'acappella': 'acappella', 'accapella': 'acappella', 'clubmix': 'club', 'clubversie': 'club', 'radioversie': 'radio',
  'radioedit': 'radio', 'radiomix': 'radio', 'liveversie': 'live', 'dubmix': 'dub', 'concert': 'live',
};

/// De woorden van een versie, gevouwen en vergelijkbaar: "Todd Terry's Club Remix (Full Version)" wordt todd, terry,
/// club, remix, extended, version.
List<String> versieWoorden(String s) {
  final x = vouw(rechteTekens(s).toLowerCase())
      .replaceAll(RegExp(r'\ba[\s\-]?cap+ell?a\b'), 'acappella')
      .replaceAll(RegExp(r"'s\b"), '')
      .replaceAll(RegExp(r'\btwaalf(?=\s*inch)'), '12')
      .replaceAll(RegExp(r'\bzeven(?=\s*inch)'), '7')
      .replaceAllMapped(RegExp(r'\b(12|7)\s*(?:"|inch|\x27\x27)'), (m) => ' ${m[1]}inch ');
  return [
    for (final w in x.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.isNotEmpty) _zelfde[w] ?? w
  ];
}

/// De sleutel waarop twee regels dezelfde versie zijn: "Grip's" is "Grips", en de volgorde van twee haakjes telt niet.
String merkSleutel(String merk) => ([
      for (final w in versieWoorden(merk))
        if (w != 'version' && w != 'the') w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w
    ]..sort())
        .join(' ');

/// Wat voor soort versie, zonder naam erbij.
const kVersieSoorten = {
  'club', 'radio', 'extended', 'short', 'live', 'dub', 'instrumental', 'acoustic', 'acappella', 'original', 'main', 'vocal',
};

Set<String> sterkeWoorden(String s) => {for (final w in versieWoorden(s)) if (!kZwakkeVersiewoorden.contains(w)) w};

/// Hoogstens zoveel tekens apart (invoegen, weglaten, verwisselen).
bool bijnaZelfdeWoord(String a, String b) {
  if (a == b) return true;
  final kort = a.length < b.length ? a.length : b.length;
  final mag = kort >= 8 ? 2 : (kort >= 5 ? 1 : 0);
  if (mag == 0 || (a.length - b.length).abs() > mag) return false;
  var rij = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final nieuw = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      final gelijk = a[i - 1] == b[j - 1] ? rij[j - 1] : rij[j - 1] + 1;
      final ander = (rij[j] < nieuw[j - 1] ? rij[j] : nieuw[j - 1]) + 1;
      nieuw[j] = gelijk < ander ? gelijk : ander;
    }
    rij = nieuw;
  }
  return rij.last <= mag;
}

bool bevatWoord(Set<String> set, String w) => set.any((x) => bijnaZelfdeWoord(x, w));

final mixWoord = RegExp(r'\b(re-?mix|rmx|mix|dub|re-?work|bootleg)\b', caseSensitive: false);

final djMix = RegExp(r'[\(\[]\s*mixed\s*[\)\]]', caseSensitive: false);
