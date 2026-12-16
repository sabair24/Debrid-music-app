/// Kerst hoort apart (Saber, 16-12-2026: "als het kerst is altijd naar kerst ongeacht, wat dit wil ik niet horen in de
/// zomer haha").
///
/// Eén regel voor de hele app: wat een kerstnummer is ([isKerstnummer]) en in welke verzameling het hoort
/// ([kerstVerzamelingUit]). Wie hem gebruikt: de wachter die kerstnummers op de pc verhuist (kerstwacht.dart), een
/// radio die niet over kerst gaat ([kerstPast]), wat je van een radio houdt (`RadioSessie.doelVan`), de voorstellen
/// voor verzamelingen (`voorstellenUit`) en Aanbevolen (`goedOmTeOntdekken`).
///
/// **Op de titel, en het album of het genre hoogstens als steun.** Gemeten op de bibliotheek van 16-12-2026 (2422
/// nummers): "Lady Marmalade (live From the Crazy Horse)" staat op "Christmas in Paris" met genre "Christmas Music", en
/// Roxettes "It Must Have Been Love" op een single met "(Christmas for the Broken Hearted)" in de naam. Geen van beide
/// is een kerstnummer. En Madonna's "Holiday", "Snow (Hey Oh)", "Santa Maria" en Billie Holiday ook niet.
library;

import 'radiokeuze.dart' show vouw;

/// De naam als er nog geen kerstverzameling is.
const String kKerstVerzameling = 'Kerstmuziek';

/// Klein, zonder accenten en leestekens; een weglatingsteken verdwijnt ("Santa's" → "santas"), de rest wordt een
/// spatie.
String _kaal(String s) => vouw(s.toLowerCase())
    .replaceAll(RegExp("[’‘'`´]"), '')
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();

/// Het woord zelf, in de talen van zijn bibliotheek. Niet "Kersten": dat is een achternaam.
final RegExp _woord = RegExp(r'\b(christmas\w*|x ?mas|kerst(?!en\b)\w*|noels?|weihnacht\w*|navidad|navide\w+|natale|'
    r'feliz natal)\b');

/// Het woord staat er, maar het nummer is het niet: Roxette (zie boven), de filmmuziek van Sakamoto, en de plaat bij
/// de film van Tim Burton.
final RegExp _tochNiet =
    RegExp(r'christmas for the broken ?hearted|christmas mr lawrence|nightmare before christmas');

/// Kerstnummers die het woord niet dragen. Alleen titels die niets anders kunnen zijn.
final RegExp _titel = RegExp(r'\b(jingle bells?|silver bells|carol of the bells|sleigh (ride|bells)|let it snow|'
    r'winter wonderland|rudolph the|run rudolph|reindeer|frosty the snowman|silent night|stille nacht|douce nuit|'
    r'holy night|minuit chretiens?|santa (claus|baby|tell me|cant|bring|stole|looked|doesnt|wont|is (coming|back))|'
    r'santas (coming|sleigh|little|got|helpers?)|(dear|hey|hello|secret|mr|mister) santa|happy holidays?|'
    r'home for the holidays?|holidays are coming|holiday season|little drummer boy|deck the halls?|'
    r'most wonderful time of the year|beginning to look a lot like|underneath the tree|mistletoe|hark the herald|'
    r'come all ye faithful|adeste fideles|away in a manger|god rest (ye|you) merry|we three kings|'
    r'little town of bethlehem|ding dong merrily|twelve days of|good king wenceslas|in dulci jubilo|chestnuts roasting|'
    r'fairytale of new york|mele kalikimaka|dominick the donkey|mr grinch|petit papa|vive le vent|mon beau sapin|'
    r'tannenbaum|denneboom|herdertjes lagen|midden in de winternacht|nu zijt wellekome)\b');

/// Vaak kerst, maar niet altijd: "Joy to the World" is ook een popnummer van Three Dog Night, "My Favorite Things" ook
/// van John Coltrane. Alleen als het album of het genre het ook zegt.
final RegExp _misschien = RegExp(r'\b(baby its cold outside|joy to the world|snowman|auld lang syne|ave maria|'
    r'my favou?rite things|walking in the air|gloria in excelsis|o come o come emmanuel)\b');

final RegExp _albumOok = RegExp(r'\b(holiday (album|collection|songs|hits|season|favou?rites)|for the holidays|'
    r'happy holidays?)\b');
final RegExp _genreOok = RegExp(r'\b(holidays?|festive)\b');
final RegExp _live = RegExp(r'\blive\b');

/// Gaat deze tekst over kerst — de naam van een verzameling, de zin van een radio, een genre?
bool noemtKerst(String? tekst) {
  if (tekst == null) return false;
  final k = _kaal(tekst);
  return _woord.hasMatch(k) && !_tochNiet.hasMatch(k);
}

/// Vraagt een zin om kerst ("Zeg wat je wil horen"), ook zonder het woord: "muziek voor de feestdagen", "holiday
/// songs", "zoiets als Let It Snow"? Ruimer dan [noemtKerst]: een kerstradio die zichzelf niet herkent, zou elk
/// kerstnummer weren.
bool zinVraagtKerst(String? zin) {
  if (zin == null) return false;
  final k = _kaal(zin);
  return noemtKerst(zin) || _titel.hasMatch(k) || _zin.hasMatch(k);
}

final RegExp _zin = RegExp(r'\b(feestdagen|holiday (songs?|music|season|hits|classics)|advent|santa|eindejaars\w*)\b');

/// Is dit een kerstnummer?
///
/// - De titel zegt het, met het woord of als een bekende kersttitel: ja.
/// - Een titel die vaak kerst is ("Baby, It's Cold Outside"): als het album of het genre het ook zegt.
/// - Elke andere titel ("Snowflakes of Love"): alleen als het album én het genre het allebei zeggen, en het geen
///   live-opname is — zo'n plaat neemt een gewoon concert mee.
bool isKerstnummer(String titel, {String? album, String? genre}) {
  final t = _kaal(titel);
  if (_tochNiet.hasMatch(t)) return false;
  if (_woord.hasMatch(t) || _titel.hasMatch(t)) return true;
  final albumZegtHet = noemtKerst(album) || (album != null && _albumOok.hasMatch(_kaal(album)));
  final genreZegtHet = noemtKerst(genre) || (genre != null && _genreOok.hasMatch(_kaal(genre)));
  if (_misschien.hasMatch(t)) return albumZegtHet || genreZegtHet;
  return albumZegtHet && genreZegtHet && !_live.hasMatch(t);
}

/// Mag dit nummer in een radio die wel of niet over kerst gaat ([kerst])? In een gewone radio nooit een kerstnummer,
/// ook niet van de artiest waar hij mee begint: het bekendste nummer van Mariah Carey is er een.
bool kerstPast(String titel, {String? album, required bool kerst}) => kerst || !isKerstnummer(titel, album: album);

/// Is [naam] je kerstverzameling?
bool isKerstVerzameling(String? naam) => noemtKerst(naam);

/// Waar kerst naartoe gaat: [kKerstVerzameling] als die er is, anders een verzameling die naar kerst heet (hernoemde je
/// hem naar "Kerst", dan die), anders [kKerstVerzameling] als nieuwe.
String kerstVerzamelingUit(Iterable<String> namen) {
  final goed = [for (final n in namen) if (isKerstVerzameling(n)) n]
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  for (final n in goed) {
    if (n.toLowerCase() == kKerstVerzameling.toLowerCase()) return n;
  }
  return goed.isEmpty ? kKerstVerzameling : goed.first;
}

/// [kerstVerzamelingUit] over de verzamelingen van nu. Ingehangen vanuit main.dart.
String Function() kerstBestemming = () => kKerstVerzameling;
