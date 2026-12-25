import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import 'album_facts.dart' show kSidecarName;
import 'audioformaten.dart';
import 'editions.dart';
import 'flac_tags.dart';
import 'mp3_duur.dart' show readMp3Duur;
import 'mp3_tags.dart';
import 'verzameling.dart' show verzamelMap;
import 'vinyl.dart' show officieleBronUitTags;
import 'echtheid.dart';
import 'echtheid_oordelen.dart';
import 'integriteit.dart';
import 'keuring.dart';
import 'nultoets.dart' show Nuluitkomst;
import 'nultoets_meter.dart' show nulSleutel, nultoetsUitslag;
import 'paths.dart' show keuringMap, torrentWerkMap;
import 'kopiesoort.dart' show herNoemSoort;
import 'versies.dart' show versies;
import 'vaste_keuze.dart';
import 'wavpack_kop.dart' show readWvKop;

/// Where a downloaded release belongs in the folder tree.
enum RelKind { album, single, compilation }

/// Album/artist/track names as the user typed them differ in punctuation ("Backstreet's Back"
/// with a curly ’ vs a straight ') — which used to split ONE album into two. Normalise for
/// COMPARISON only (never for display): unify quotes/dashes, drop punctuation, fold whitespace.
/// De patronen als top-level `final`, niet in de body van [normKey].
///
/// Ze stonden binnenin, en dan bouwt Dart bij ELKE aanroep vijf nieuwe RegExp-objecten en compileert
/// het patroon opnieuw. Deze functie draait per toetsaanslag over de hele bibliotheek en zit ook in
/// de binnenlus van [redundantAlbums] — dat werd zo een paar duizend verse regexen per letter.
/// De rest van dit bestand deed het al goed (`_featRe`, `_compilationRe`, `_variousRe`); deze vijf
/// waren over het hoofd gezien.
final _krulQuote = RegExp(r'[‘’ʼ´`]');
final _dubbelQuote = RegExp(r'[“”]');
final _langStreepje = RegExp(r'[‐-―−]');
final _nietAlfanumeriek = RegExp(r'[^a-z0-9]+');
final _spaties = RegExp(r'\s+');

/// Dezelfde reparatie, voor de drie functies die toen zijn overgeslagen.
///
/// [fileWords] en [baseName] zitten in de binnenlus van het zoeken: ze draaien per aangeboden
/// bestand per zoekopdracht, en [fileWords] bouwde er drie per aanroep — waarvan één (het kale
/// tracknummer) binnen een closure, dus per WOORD opnieuw. Dat is precies de fout die hierboven
/// beschreven staat, één bestand verderop blijven staan.
final _bestandsExtensie = RegExp(r'\.[a-z0-9]{2,4}$');
final _kaalTracknummer = RegExp(r'^\d{1,3}$');
final _padScheiding = RegExp(r'[\\/]');

/// Wat [normKey] al eens uitrekende, per invoer. De functie is zuiver, dus onthouden is altijd juist.
///
/// **Waarom (Shield, 17-10-2026).** Een artiestpagina bouwt zich bij het openen een keer of twintig
/// opnieuw op (elke bron die binnenkomt), en elke keer zocht ze haar albums door van ÉLK album
/// `artistKey` uit te rekenen — vijf regex-vervangingen plus het vouwen van accenten, voor duizenden
/// albums. Gemeten in de meetbouw b11980: twintig keer bouwen kostte samen 1,3 s op de hoofddraad, en
/// het openen haperde daardoor tot 150 ms per beeld. Een opzoeking in een map is een fractie daarvan.
///
/// Begrensd: vol is leeg, en dan wordt er gewoon weer gerekend. Zo groeit het geheugen nooit mee met
/// een zoeksessie over honderdduizend bestandsnamen.
final Map<String, String> _normGeheugen = <String, String>{};
const int kNormGeheugenMax = 20000;

String normKey(String s) {
  final al = _normGeheugen[s];
  if (al != null) return al;
  final k = _normKeyVers(s);
  if (_normGeheugen.length >= kNormGeheugenMax) _normGeheugen.clear();
  _normGeheugen[s] = k;
  return k;
}

String _normKeyVers(String s) {
  final unified = _fold(s
      .toLowerCase()
      .replaceAll(_krulQuote, "'")
      .replaceAll(_dubbelQuote, '"')
      .replaceAll(_langStreepje, '-'));
  // **Een apostrof VERDWIJNT, hij wordt geen spatie.** Elk ander leesteken scheidt twee woorden,
  // maar een apostrof staat er juist middenin: "Driver's" werd "driver s" en dat is iets anders dan
  // "drivers". Gemeten op 05-09-2026 stond die groep daardoor twee keer in de artiestenlijst, als
  // "Driver's Seed" én "Drivers Seed". Dezelfde klasse als "Guns N' Roses" tegen "Guns N Roses".
  //
  // Dit verruimt alleen: het voegt precies die twee spellingen samen die enkel in een apostrof
  // verschillen, en twee ECHT verschillende namen die alleen daarin verschillen bestaan niet.
  final stripped = unified.replaceAll("'", '').replaceAll(_nietAlfanumeriek, ' ');
  return stripped.trim().replaceAll(_spaties, ' ');
}

/// Accented letters folded to their plain form, so "Beyoncé" and "Beyonce" are one name.
/// Without this the accent is stripped as punctuation ("beyonc") and the two never match.
const _accents = <String, String>{
  'a': 'àáâãäåāăą',
  'e': 'èéêëēĕėęě',
  'i': 'ìíîïĩīĭįı',
  'o': 'òóôõöøōŏő',
  'u': 'ùúûüũūŭůűų',
  'c': 'çćĉċč',
  'n': 'ñńņň',
  'y': 'ýÿŷ',
  'z': 'żźž',
  's': 'šśŝş',
  'd': 'ďđð',
  'g': 'ğĝģ',
  't': 'ťţ',
  'r': 'ŕř',
  'l': 'łľĺļ',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
};

final Map<int, String> _foldMap = {
  for (final e in _accents.entries)
    for (final ch in e.value.runes) ch: e.key,
};

String _fold(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final plain = _foldMap[r];
    if (plain != null) {
      b.write(plain);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// [s] klein en zonder accenten ("Hélène Ségara Voici" → "helene segara voici"), voor de tweede vraag van een
/// Soulseek-ronde (`SoulseekService._searchOnce`). Null als er niets te vouwen viel.
///
/// Saber, 22-11-2026: *"in soulseek veelal, de accenten niet gebruikt worden of teveel, dus dit mag geen impact hebben op
/// resultaten"*. Soulseek telt "ségara" en "segara" als verschillende woorden: gemeten op 26-10-2026 gaf "france gall
/// débranche" 789 bestanden en "france gall debranche" 550 — elk een ander deel van wat er is. Met beide vormen in één
/// ronde maakt het niet meer uit hoe een naam in je tags staat; het vergelijken achteraf vouwt al ([fileWords]).
String? zonderAccentenVoorZoeken(String s) {
  final klein = s.toLowerCase();
  if (!_buitenAscii(klein)) return null;
  final gevouwen = _fold(klein);
  return gevouwen == klein ? null : gevouwen;
}

/// "feat." and friends, as they appear in an artist tag or a title.
/// Deliberately NOT "&" or "and": "Simon & Garfunkel" and "Hall & Oates" are single acts, and
/// splitting those would invent artists that don't exist.
///
/// "with" en "duet with" tellen ALLEEN mee als er een haakje voor staat, en dat verschil is de hele
/// veiligheid. Los in een titel is "with" doodgewoon: "Dancing With Myself" zou dan Myself als
/// gastartiest krijgen. Achter een haakje is het dat nooit — daar staat een credit.
///
/// **Waarom het erbij moest.** Gemeten op 01-09-2026: het bestand "The Closer I Get To You (Duet
/// With Luther Vandross)" bleef als enige van tien onder "Niet op deze uitgave" staan. MusicBrainz
/// schrijft die rij als "The Closer I Get to You" met de credit "Beyoncé & Luther Vandross" ernaast,
/// dus het bewijs lag er — maar zolang hier geen gast uit die titel kwam, kwam de vergelijking die
/// dat bewijs gebruikt niet eens op gang.
final _featRe = RegExp(
  r'\s*(?:[\(\[]\s*(?:duet\s+)?with\b|[\(\[]?\s*\b(?:feat\.?|ft\.?|featuring|met|w/)\b)\s*\.?\s*',
  caseSensitive: false,
);

/// Inside the featured PART, these do separate names — "feat. Beyoncé & Kanye" is two people.
final _featSplitRe = RegExp(r'\s*(?:,|&|\+|\band\b|\ben\b|\bx\b)\s*', caseSensitive: false);

/// The main artist and everyone featured on the track.
///
/// A track credited "Lady Gaga feat. Beyoncé" belongs on Lady Gaga's album — so the MAIN artist
/// is what the library groups and files by, and the featured names ride along for display.
/// The credit hides in either field depending on the ripper: sometimes the artist tag carries it,
/// sometimes the title does ("Telephone (feat. Beyoncé)").
({String main, List<String> featured}) splitFeatured(String artist, String title) {
  // Onthouden, zoals [normKey]: de bibliotheek vraagt dit bij elke verversing voor elk nummer opnieuw (op de Shield
  // 48 ms per keer). De gasten gaan als kopie mee: wie er een naam bij zet, raakt het onthouden antwoord niet.
  final k = (artist, title);
  final al = _gastGeheugen[k];
  if (al != null) return (main: al.main, featured: [...al.featured]);
  final vers = _splitFeaturedVers(artist, title);
  if (_gastGeheugen.length >= kNormGeheugenMax) _gastGeheugen.clear();
  _gastGeheugen[k] = (main: vers.main, featured: [...vers.featured]);
  return vers;
}

final Map<(String, String), ({String main, List<String> featured})> _gastGeheugen = {};

({String main, List<String> featured}) _splitFeaturedVers(String artist, String title) {
  final featured = <String>[];
  var main = artist.trim();

  /// Waar de gastgroep ophoudt: bij het haakje dat het OPENINGShaakje sluit.
  ///
  /// **Waarom niet "de laatste haak weghalen".** Dat stond hier, en bij een titel met twee groepen
  /// las het de tweede mee. Gezien op 09-09-2026 bij Adele *30*: `All Night Parking (With Erroll
  /// Garner) (Interlude)` leverde als gastnaam `Erroll Garner) (Interlude` op — dat stond zo onder
  /// de rij, en het is ook wat er in de tags terecht zou komen.
  ///
  /// Een teller en niet "de eerste haak": `(feat. A (B))` hoort `A (B)` te geven, niet `A (B`.
  String totDeSluiting(String s) {
    var diep = 0;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == '(' || c == '[') {
        diep++;
      } else if (c == ')' || c == ']') {
        if (diep == 0) return s.substring(0, i);
        diep--;
      }
    }
    return s;
  }

  void harvest(String s) {
    for (final part in s.split(_featRe).skip(1)) {
      // Geen tweede knip meer op een sluithaak: [totDeSluiting] heeft die van de gastgroep al
      // weggelaten, en nog eens strippen at `A (B)` weer af tot `A (B`.
      final cleaned = totDeSluiting(part).trim();
      for (final name in cleaned.split(_featSplitRe)) {
        final n = name.trim();
        if (n.isEmpty || n.length > 60) continue;
        if (featured.any((f) => artistKey(f) == artistKey(n))) continue;
        featured.add(n);
      }
    }
  }

  if (_featRe.hasMatch(main)) {
    harvest(main);
    main = main.split(_featRe).first.trim();
  }
  if (_featRe.hasMatch(title)) harvest(title);

  // Never list the main artist as their own guest.
  featured.removeWhere((f) => artistKey(f) == artistKey(main));
  return (main: main.isEmpty ? artist.trim() : main, featured: featured);
}

/// De eigen artiestnaam vooraan een titel weghalen: `Whigfield - Sexy Eyes` wordt `Sexy Eyes`.
///
/// **De strengheid is hier het hele punt, en dat is GEMETEN.** Op 05-09-2026 over de bibliotheek
/// (1255 nummers) staat de artiestnaam bij zeven nummers ergens in de titel. Zes daarvan horen daar
/// gewoon thuis:
///
///     "Beyoncé Interlude"                                  [Beyoncé]
///     "Ho Ho Vengaboys!"                                   [Vengaboys]
///     "This Beat is Technotronic (Dust Mix)"               [Technotronic]
///     "Against All Odds (…) (feat. Westlife)"              [Westlife]
///     "If I Lose Myself (Alesso vs. OneRepublic remix)"    [OneRepublic]
///     "C U When U Get There (Coolio's Album Version)"      [Coolio Featuring 40 Thevz]
///
/// Eén is fout: `Whigfield - Sexy Eyes (David's Epic Edit)`. Een regel die "de artiestnaam komt in
/// de titel voor" als aanleiding neemt, sloopt dus zes goede titels om één te repareren.
///
/// Daarom deze vorm en geen andere: de titel moet BEGINNEN met de artiest, gevolgd door een streepje
/// mét spaties eromheen, en het linkerdeel moet na [artistKey] gelijk zijn aan de hoofdartiest van
/// datzelfde bestand. Geen gelijkenis, geen "bevat" — gelijk. Zo blijft "Ho Ho Vengaboys!" heel.
String zonderArtiestVoorop(String titel, String artiest) {
  final hoofd = splitFeatured(artiest, titel).main.trim();
  if (hoofd.length < 2) return titel;
  final m = RegExp(r'^\s*(.+?)\s+[-–]\s+(.+)$').firstMatch(titel);
  if (m == null) return titel;
  if (artistKey(m.group(1)!) != artistKey(hoofd)) return titel;
  final rest = m.group(2)!.trim();
  if (rest.length < 2 || !RegExp('[A-Za-z]').hasMatch(rest)) return titel;
  return rest;
}

/// De gastnamen die onder een nummerrij horen: die uit je EIGEN tags, aangevuld met die van de
/// uitgave.
///
/// **Gemeld op 05-09-2026 met Christina Milians *Dip It Low (Mixes)*.** Twee rijen, allebei "Dip It
/// Low", en beide bestanden getagd als enkel "Christina Milian" — terwijl de plaat rij 2 als *feat.
/// Fabolous* uitgeeft. De rij las alleen `t.artist` en `t.title`, dus op het scherm waren de twee
/// niet uit elkaar te houden.
///
/// Jouw tags gaan vóór: heet jouw bestand al "(feat. Fabolous)", dan blijft die spelling staan en
/// komt de naam er niet een tweede keer bij. De uitgave vult alleen aan wat ontbreekt.
List<String> gastenVoorDeRij(String artiest, String titel, List<String> uitgaveGasten) {
  final eigen = splitFeatured(artiest, titel).featured;
  return [
    ...eigen,
    for (final g in uitgaveGasten)
      if (!eigen.any((e) => artistKey(e) == artistKey(g))) g,
  ];
}

/// De tegenhanger van [splitFeatured]: uit een hoofdartiest en zijn gasten weer één credit.
///
/// Bestaat omdat een gastnaam die uit een TITEL verdwijnt ergens anders terug moet komen. Neem je
/// de officiële titel "One Minute Man" over van een bestand dat "One Minute Man (Feat Ludacris)"
/// heette, dan is zonder dit nergens meer te zien dat Ludacris meespeelt — en dat is precies het
/// verlies waar [featStaart] en `_behoudTitel` al tegen beschermen.
///
/// Schrijft "feat." voluit met een punt, wat de vorm is die [_featRe] zeker terugleest: wie deze
/// credit morgen weer splitst, krijgt dezelfde namen terug.
String gastcredit(String hoofd, List<String> gasten) =>
    gasten.isEmpty ? hoofd.trim() : '${hoofd.trim()} feat. ${gasten.join(', ')}';

/// The title without its "(feat. …)" tail — for display next to a separate featured-artist line.
String titleWithoutFeat(String title) {
  if (!_featRe.hasMatch(title)) return title;
  final cut = title.split(_featRe).first.trim();
  return cut.replaceAll(RegExp(r'[\(\[]\s*$'), '').trim();
}

/// De "(feat. …)"-staart van een titel, mét zijn haakjes — leeg als er geen gasten genoemd worden.
///
/// De tegenhanger van [titleWithoutFeat]: die geeft de kop, dit geeft de staart. Bestaat omdat een
/// gastenlijst informatie is die nergens anders staat, en dus nergens stilletjes van een titel af
/// mag vallen. Zie [titelNaOvername].
String featStaart(String titel) {
  final kaal = titleWithoutFeat(titel);
  if (kaal.isEmpty || kaal.length >= titel.length) return '';
  final staart = titel.substring(kaal.length).trim();
  // Alleen een staart tussen haakjes telt. De herkenning kent ook `met` als gastwoord, en dat is
  // een doodgewoon Nederlands woord: zonder deze eis zou "Samen met jou" een gastenlijst krijgen en
  // hier een titel blijven staan die de persing terecht wilde corrigeren.
  return staart.startsWith('(') || staart.startsWith('[') ? staart : '';
}

/// Comparison key for an ARTIST. On top of [normKey] it drops a leading "the", because "The
/// Doors" and "Doors" are one act. Deliberately artist-only: for an ALBUM the leading word is
/// part of the title ("The Wall" is not "Wall").
String artistKey(String s) {
  final k = normKey(s);
  return k.startsWith('the ') ? k.substring(4) : k;
}

/// Is [kandidaat] dezelfde naam als [naam], met een aanspreking ervoor? "Ms. Lauryn Hill" is "Lauryn Hill"; "DJ Khaled" is geen
/// "Khaled" en "Pink Floyd" geen "Pink".
///
/// **Waarom (Saber, 09-11-2026, "ik mis heel veel resultaten").** Bij Deezer en MusicBrainz heet de echte "Ms. Lauryn Hill"
/// (Deezer 1117, 557.606 fans). Onder de exacte naam "Lauryn Hill" staat daar een christelijke zangeres (Deezer 127408692, 1.775
/// fans), en die kreeg de hele artiestpagina: twee platen, en de echte alleen via Discogs.
///
/// Bewust alleen aansprekingen. Gemeten over de 562 namen in de bibliotheek: 21 keer heeft een langere naam vijf keer of meer
/// fans dan de exacte (Pink Floyd bij Pink, Five Finger Death Punch bij Five); dat zijn andere artiesten, en meer fans zegt
/// daar niets.
bool isAansprekingVan(String kandidaat, String naam) {
  final k = artistKey(kandidaat), n = artistKey(naam);
  if (n.isEmpty) return false;
  return const ['ms', 'mrs', 'mr', 'miss'].any((voor) => k == '$voor $n');
}

/// Zoveel keer meer fans moet de naam met aanspreking hebben om van de exacte naam te winnen. Lauryn Hill: 314 keer.
const int kAansprekingWint = 20;

/// Hoeveel letters met een teken erop deze naam draagt — "Édith Piaf" heeft er één, "Edith Piaf"
/// geen.
///
/// Geteld op de letters zelf en niet op de bytes: een naam met twee accenten hoort te winnen van
/// een naam met één.
int _accenten(String s) {
  var n = 0;
  for (final r in s.runes) {
    // Alles buiten ASCII dat een LETTER is. `normKey` vouwt die weg, en juist daarom staan deze
    // twee spellingen hier naast elkaar.
    if (r > 127 && String.fromCharCode(r).toLowerCase() != String.fromCharCode(r).toUpperCase()) {
      n++;
    }
  }
  return n;
}

/// Given every spelling of one artist found in the library (spelling → how many tracks use it),
/// pick the one to SHOW. Most-used wins; ties go to the tidiest capitalisation, so "Lady Gaga"
/// beats "Lady GaGa" rather than the winner depending on alphabetical luck.
///
/// **Behalve bij accenten — die gaan vóór het aantal.** Gemeten over Sabers bibliotheek op
/// 05-09-2026: "Edith Piaf" stond er tien keer en "Édith Piaf" één keer, dus toonde de app *Edith
/// Piaf*. Hetzelfde bij "Hélène Segara" boven **Ségara** en "Tiesto" boven **Tiësto**.
///
/// Tellen helpt hier niet, en dat is geen toeval: rippers en tagprogramma's STRIPPEN accenten, ze
/// verzinnen ze niet. Staan twee spellingen van dezelfde naam naast elkaar en verschillen ze alleen
/// in tekens, dan is de accentversie de echte — hoe vaak de kale ook voorkomt. De meerderheid is
/// juist het bewijs van de schade.
String canonicalName(Map<String, int> spellings) {
  final names = spellings.keys.toList();
  if (names.length == 1) return names.first;
  names.sort((a, b) {
    final byAccent = _accenten(b).compareTo(_accenten(a));
    if (byAccent != 0) return byAccent;
    final byCount = (spellings[b] ?? 0).compareTo(spellings[a] ?? 0);
    if (byCount != 0) return byCount;
    final byOdd = _oddCaps(a).compareTo(_oddCaps(b)); // fewer mid-word capitals first
    if (byOdd != 0) return byOdd;
    final byShape = _shapeScore(b).compareTo(_shapeScore(a)); // avoid ALL CAPS / all lowercase
    if (byShape != 0) return byShape;
    return a.compareTo(b); // last resort: stable
  });
  return names.first;
}

/// Capital letters that don't start a word — the mark of an odd spelling like "GaGa".
int _oddCaps(String s) {
  var odd = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    final isUpper = c.toUpperCase() == c && c.toLowerCase() != c;
    if (!isUpper) continue;
    final prev = i == 0 ? ' ' : s[i - 1];
    if (RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(prev)) odd++;
  }
  return odd;
}

/// 2 = looks deliberately capitalised, 1 = all lowercase, 0 = ALL CAPS.
int _shapeScore(String s) {
  final letters = s.replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
  if (letters.isEmpty) return 1;
  final caps = letters.split('').where((c) => c.toUpperCase() == c && c.toLowerCase() != c).length;
  if (caps == letters.length) return 0;
  if (caps == 0) return 1;
  return 2;
}

/// Even looser key, for SEARCH only: drop every non-alphanumeric character entirely (instead of
/// turning it into a space). normKey("Backstreet's Back") is "backstreet s back", so someone
/// typing "backstreets back" would find nothing; squashed, both become "backstreetsback".
final _nietAlfanumeriekLos = RegExp(r'[^a-z0-9]');

String searchKey(String s) => s.toLowerCase().replaceAll(_nietAlfanumeriekLos, '');

/// Album names that mean "this is a compilation", not a studio album. Deliberately narrow — a
/// wrong guess only misfiles, and the user explicitly wants Live/Best-of/compilations KEPT as
/// their own releases rather than merged away.
final _compilationRe = RegExp(
  r'\b(greatest hits|best of|the hits|the essential|essential|collection|anthology|'
  r'compilation|verzamel|megamix|top \d+|hitzone|now that s what|absolute (dance|music)|'
  r'club sounds|the very best|singles collection|b sides|rarities)\b',
);

const _variousArtists = 'Various Artists';
final _variousRe = RegExp(r'^(various|various artists|va|verschillende|diverse)', caseSensitive: false);

/// Classify one downloaded track's release from its tags.
/// [trackCount] is het aantal volgens een OFFICIËLE uitgave; [totaalVolgensTags] is wat het bestand
/// zelf beweert. Bewust twee dingen: de regel "één of twee nummers is een single" mag alleen op het
/// eerste af. Ze in één parameter gooien maakte van een opwaardering met TRACKTOTAL=2 in de tags
/// ineens een single, en dat brak een bestaande test — terecht.
RelKind classifyRelease(
    {required String album,
    required String artist,
    String? albumArtist,
    int trackCount = 0,
    int totaalVolgensTags = 0}) {
  if (album.trim().isEmpty) return RelKind.single;
  final a = normKey(album);
  if (_compilationRe.hasMatch(a)) return RelKind.compilation;
  if (_variousRe.hasMatch(artist.trim())) return RelKind.compilation;
  // DE ALBUMARTIEST TELT OOK, en dat ontbrak. Hierboven staat alleen de artiest van het NUMMER, en die
  // is bij een greep uit een verzamelbox gewoon de echte zanger. Gemeten geval: zoeken op "Khaled Didi"
  // leverde een bestand met ARTIST=Khaled maar ALBUMARTIST=Various Artists, TRACKTOTAL=1001 en
  // ALBUM="1001 Songs You Must Hear Before You Die". Dat werd een ALBUM van Khaled met één nummer 779
  // erin. Precies wat Saber bedoelde met "de tags die met Soulseek meekomen zijn meestal niet de goeie".
  if (_variousRe.hasMatch((albumArtist ?? '').trim())) return RelKind.compilation;
  // Geen enkele plaat heeft honderden nummers; zo'n getal komt uit een box. Ruim boven een dubbel- of
  // driedubbelalbum gelegd, want die bestaan wél en horen album te blijven.
  if (trackCount > 60 || totaalVolgensTags > 60) return RelKind.compilation;
  // A "release" of one or two tracks is a single/EP, not an album.
  if (trackCount > 0 && trackCount <= 2) return RelKind.single;
  return RelKind.album;
}

/// Make one path segment safe on Windows (and not absurdly long).
///
/// Also CANONICALISES the typography first: tags for the same album disagree about apostrophes
/// and dashes ("Backstreet's Back" vs "Backstreet’s Back"), which otherwise creates two folders
/// for one album — the same duplicate problem the library grouping had.
String safeSeg(String s) {
  var out = s
      .trim()
      .replaceAll(RegExp(r"[‘’ʼ´`]"), "'")
      .replaceAll(RegExp(r'[“”]'), '"')
      .replaceAll(RegExp(r'[‐-―−]'), '-');
  out = out.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '-');
  out = out.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[. ]+$'), '');
  if (out.isEmpty) out = 'Onbekend';
  return out.length <= 80 ? out : out.substring(0, 80).trim();
}

/// Tags we need to file a track away.
///
/// The extra three are optional because the only source that knows them is an official release —
/// a peer's file has whatever its ripper felt like writing. When they ARE known this is the
/// authority a download is filed and retagged by, instead of the peer's own idea of the record.
class TrackTags {
  final String title, artist, album;
  final int trackNo;

  /// Who the RECORD is by, which is not always who the track is by: a duet's ARTIST is both names,
  /// its ALBUMARTIST is whose album it is. Without it a guest credit scatters an album in Roon.
  final String? albumArtist;

  /// How many tracks the release holds, and what year it came out.
  final int trackTotal;
  final int? year;

  /// Hoe lang dit nummer volgens de uitgave duurt, in seconden. Null als de catalogus het niet zei.
  ///
  /// **Waarom dit veld er is.** Zonder looptijd kon de filer niet zien dat een heropname een ándere
  /// opname is. Gemeld op Sting: *Fields of Gold (My Songs Version)* uit 2019 (3:47) werd gelezen als
  /// de plaat uit 1993 (3:39) die al in de kast stond — dezelfde artiest, dezelfde titel — en het net
  /// binnengehaalde bestand werd vervolgens van schijf GEWIST met de melding "had je al". De klok was
  /// het enige dat die twee kon scheiden en hij kwam nooit aan.
  final int? seconds;

  /// Komen deze tags uit het BESTAND zelf in plaats van uit een officiële uitgave?
  ///
  /// Dit onderscheid was er niet, en werd afgeleid uit "draagt hij albumartiest/totaal/jaar?" — wat
  /// klopte zolang [readTags] die drie velden niet las. Zodra dat wél nodig werd (een greep uit een
  /// verzamelbox is alleen aan ALBUMARTIST te herkennen) viel die afleiding om: een bestand van een
  /// uploader zou ineens "gezaghebbend" heten en [stampTags] zou zijn eigen tags over zichzelf heen
  /// gaan schrijven. Daarom nu een expliciet vlaggetje in plaats van een gok.
  final bool vanBestand;

  const TrackTags({
    required this.title,
    required this.artist,
    required this.album,
    required this.trackNo,
    this.albumArtist,
    this.trackTotal = 0,
    this.year,
    this.seconds,
    this.vanBestand = false,
  });

  /// True when this came from an official release rather than from a downloaded file's own tags.
  bool get isAuthoritative => !vanBestand && (trackTotal > 0 || year != null || albumArtist != null);

  /// Dezelfde tags met een andere looptijd: die van de kopieën zelf, als de uitgave ernaast zat
  /// (`lengteVanDeMeerderheid` in kandidatenzeef.dart).
  TrackTags metSeconden(int? s) => TrackTags(
      title: title,
      artist: artist,
      album: album,
      trackNo: trackNo,
      albumArtist: albumArtist,
      trackTotal: trackTotal,
      year: year,
      seconds: s,
      vanBestand: vanBestand);

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        'album': album,
        'trackNo': trackNo,
        if (albumArtist != null) 'albumArtist': albumArtist,
        if (trackTotal > 0) 'trackTotal': trackTotal,
        if (year != null) 'year': year,
        // Meebewaren, want een download die na een herstart verdergaat moet dezelfde looptijd
        // meenemen — anders staat de filer straks weer zonder klok en is de reparatie weg.
        if (seconds != null) 'seconds': seconds,
      };

  static TrackTags? fromJson(Map<String, dynamic> j) {
    final title = (j['title'] ?? '').toString();
    if (title.isEmpty) return null;
    return TrackTags(
      title: title,
      artist: (j['artist'] ?? '').toString(),
      album: (j['album'] ?? '').toString(),
      trackNo: (j['trackNo'] as num?)?.toInt() ?? 0,
      albumArtist: j['albumArtist']?.toString(),
      trackTotal: (j['trackTotal'] as num?)?.toInt() ?? 0,
      year: (j['year'] as num?)?.toInt(),
      seconds: (j['seconds'] as num?)?.toInt(),
    );
  }

  /// The Vorbis comments this authority dictates. Only these; everything else in the file stays.
  /// Both spellings of the total, always together.
  ///
  /// Vorbis never settled on one: rippers write TRACKTOTAL, TOTALTRACKS, or both. Writing only
  /// TRACKTOTAL and leaving a stale TOTALTRACKS behind puts two different answers in one file, and
  /// which one you get depends on the reader. Measured on the real Backstreet's Back after the
  /// first normalisation: TRACKTOTAL=16 beside TOTALTRACKS=11 in the same file. This app read 16 and
  /// showed one tile; Roon or a phone reading the other field would still see the record split.
  Map<String, String?> get vorbisFields => {
        'TITLE': title,
        'ARTIST': artist,
        if ((albumArtist ?? '').isNotEmpty) 'ALBUMARTIST': albumArtist,
        'ALBUM': album,
        if (trackNo > 0) 'TRACKNUMBER': '$trackNo',
        if (trackTotal > 0) 'TRACKTOTAL': '$trackTotal',
        if (trackTotal > 0) 'TOTALTRACKS': '$trackTotal',
        if (year != null) 'DATE': '$year',
      };
}

/// An official release, used to decide what each downloaded file IS.
///
/// Soulseek serves one song under a dozen names — "13 Anywhere for You", "19. Backstreet Boys -
/// Anywhere For You", "…The Essential Backstreet Boys - 01 - Anywhere for You" — and each carries
/// its own tags to match. Rather than trusting any of them, the record itself says which track this
/// is; the peer only supplies the audio.
class ReleaseAuthority {
  final String artist, album;
  final String? albumArtist;
  final int? year;

  /// The official tracklist, in order.
  final List<ChoiceTrack> tracks;

  const ReleaseAuthority({
    required this.artist,
    required this.album,
    required this.tracks,
    this.albumArtist,
    this.year,
  });

  TrackTags forTrack(ChoiceTrack t, int trackNo) => TrackTags(
        title: t.title,
        artist: artist,
        album: album,
        albumArtist: albumArtist ?? artist,
        trackNo: trackNo,
        trackTotal: tracks.length,
        year: year,
        // De officiële looptijd gaat mee tot in de filer. Zie [TrackTags.seconds]: zonder dit werd
        // een heropname voor de oude plaat aangezien en het nieuwe bestand weggegooid.
        seconds: t.seconds,
      );

  /// Which official track a peer's file is, or null when nothing matches well enough.
  ///
  /// Matched on the NAME and the running time — never on the number in the filename, which is the
  /// thing that is wrong. A file from a compilation says "01" for what is track 2 of this record.
  TrackTags? match(String filename, int durationSec) {
    final hit = matchOfficial(tracks, baseName(filename), durationSec);
    if (hit == null) return null;
    return forTrack(hit, tracks.indexOf(hit) + 1);
  }
}

/// The official track that [name] (a filename or a title) and [durationSec] describe, or null.
///
/// Shared so the album download and the "take this numbering" dialog agree about what counts as
/// the same song — two answers to that question would be one answer too many.
ChoiceTrack? matchOfficial(List<ChoiceTrack> official, String name, int durationSec) {
  ChoiceTrack? best;
  var bestScore = 0.0;
  final words = fileWords(name);
  for (final o in official) {
    // **Een versiemerk dat maar aan één kant staat, betekent een andere opname.**
    //
    // Dit ontbrak, en `sameTitle` in `completeness.dart` had de regel wél — twee antwoorden op één
    // vraag, terwijl de uitleg hierboven belooft dat er maar één is. Gemeld op 05-09-2026: de
    // nummeringsdialoog stelde voor om Sabers "Dip It Low" (de albumversie) te koppelen aan "Dip It
    // Low (Full Intention Dub)". Drie gedeelde woorden van de zes is 0,50, plus 0,25 omdat de
    // looptijden toevallig dicht bij elkaar lagen: 0,75, ruim boven de drempel van 0,55. Zo kreeg
    // een albumversie het nummer van een remix die hij niet eens heeft.
    //
    // Nepmerken vallen hier niet onder — [versionMarkers] zeeft "(Album Version)" al weg, dus die
    // treffer blijft gewoon staan.
    if (!zelfdeVersiemerken(name, o.title)) continue;
    var score = wordSim(words, fileWords(o.title));
    if (normKey(name) == normKey(o.title)) score = 1;
    // A running time within twelve seconds corroborates a name that merely reads alike; a wildly
    // different one is reason to doubt it ("Get Down" against "Get Down (Extended Club Mix)").
    if (durationSec > 0 && (o.seconds ?? 0) > 0) {
      score += (durationSec - o.seconds!).abs() <= 12 ? .25 : -.25;
    }
    if (score > bestScore) {
      bestScore = score;
      best = o;
    }
  }
  // Below this the two are not the same song, and guessing would misfile the record.
  return bestScore < .55 ? null : best;
}

/// Read the tags of a downloaded file (falls back to the filename for the title).
///
/// FLAC is read with our own parser FIRST, and not only because the package chokes on values like
/// a vinyl "A3" track number: when it throws it leaves the file HANDLE OPEN, so that track can
/// never be moved or deleted again for the rest of the session — a download would sit stuck in the
/// staging folder forever. Avoiding the throwing path is the only way to avoid the leak.
TrackTags? readTags(File f) {
  final base = f.uri.pathSegments.last;
  final noExt = base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;

  // De ALBUMARTIEST hoort erbij, en dat is geen detail: een greep uit een verzamelbox is aan niets
  // anders te herkennen. De artiest van het nummer is dan gewoon de echte zanger (Khaled), en pas
  // ALBUMARTIST verraadt "Various Artists". Zonder dit veld werd zo'n bestand een album van Khaled met
  // één nummer 779 erin. [vanBestand] houdt intussen overeind dat dit géén officiële uitgave is.
  String? albumArtistVan(File g) {
    try {
      final rauw = g.path.toLowerCase().endsWith('.flac')
          ? readFlacRawFields(g)
          : readMp3RawFields(g).map((k, v) => MapEntry(k, v ?? ''));
      final v = (rauw['albumartist'] ?? '').trim();
      return v.isEmpty ? null : v;
    } catch (_) {
      return null;
    }
  }

  if (base.toLowerCase().endsWith('.flac')) {
    final v = readFlacTags(f);
    if (v != null && (v.title != null || v.artist != null || v.album != null)) {
      return TrackTags(
        title: v.title ?? noExt,
        artist: v.artist ?? '',
        album: v.album ?? '',
        trackNo: v.trackNo,
        albumArtist: albumArtistVan(f),
        trackTotal: v.trackTotal,
        vanBestand: true,
      );
    }
  }
  // Zelfde vangnet voor mp3 als hierboven voor FLAC, en het ontbrak precies waar het nodig was.
  //
  // Gemeten geval: één bestand in de wortel van de bibliotheek werd bij het opbergen overgeslagen
  // met "geen tags te lezen", terwijl de eigen ID3-lezer er zes velden uit haalt -- artiest, titel,
  // album en drie die vol reclame stonden. Het pakket claimt hem niet, en voor FLAC staat er wel een
  // terugval en voor mp3 stond er niets. Dezelfde scheefheid als bij het SCHRIJVEN: de mp3-schrijver
  // was ook op alles aangesloten behalve op de weg die hem het meest gebruikt.
  //
  // Bewust NA het pakket en niet ervoor. Het pakket leest ook ID3v1, en deze lezer heeft een
  // v2-kop nodig; ervoor zetten zou dus voor élke mp3 gaan gelden en een v1-only bestand juist
  // slechter af maken. Als vangnet raakt hij alleen de bestanden die nu helemaal niets opleveren.
  TrackTags? viaEigenId3() {
    if (!base.toLowerCase().endsWith('.mp3')) return null;
    final raw = readMp3RawFields(f);
    final titel = raw['title']?.trim() ?? '';
    final artiest = raw['artist']?.trim() ?? '';
    final album = raw['album']?.trim() ?? '';
    if (titel.isEmpty && artiest.isEmpty && album.isEmpty) return null;
    return TrackTags(
      title: titel.isEmpty ? noExt : titel,
      artist: artiest,
      album: album,
      trackNo: int.tryParse(raw['tracknumber'] ?? '') ?? 0,
      albumArtist: (raw['albumartist'] ?? '').trim().isEmpty ? null : raw['albumartist']!.trim(),
      trackTotal: int.tryParse(raw['tracktotal'] ?? '') ?? 0,
      vanBestand: true,
    );
  }

  // A staged download the package cannot parse would otherwise lock itself into the staging
  // folder: the handle it keeps on the refusal makes the file un-renameable for good.
  if (!tagParserWouldClaim(f)) return viaEigenId3();
  try {
    final m = readMetadata(f, getImage: false);
    // Niets bruikbaars gelezen: dan beslist het eigen vangnet, zoals bij een weigering. audio_metadata_reader 1.6 weigerde
    // een mp3 met reclame in TRCK ("WWW.CLUB-BOX.COM") en kwam zo bij [viaEigenId3]; 1.8.1 (14-11-2026) leest hem zonder
    // fout maar zonder titel, artiest of album — en dan werd hij "Onbekende artiest" in plaats van overgeslagen.
    if ((m.title?.trim().isEmpty ?? true) && (m.artist?.trim().isEmpty ?? true) && (m.album?.trim().isEmpty ?? true)) {
      return viaEigenId3();
    }
    return TrackTags(
      title: (m.title?.trim().isNotEmpty ?? false) ? m.title!.trim() : noExt,
      artist: (m.artist?.trim().isNotEmpty ?? false) ? m.artist!.trim() : '',
      album: m.album?.trim() ?? '',
      trackNo: m.trackNumber ?? 0,
      albumArtist: albumArtistVan(f),
      trackTotal: m.trackTotal ?? 0,
      vanBestand: true,
    );
  } catch (_) {
    return viaEigenId3();
  }
}

/// The tidy relative location for a track: `<Artist>/<Albums|Singles|Compilaties>/…`.
/// Compilations by many artists are grouped under one "Various Artists" tree so the release
/// stays together instead of being scattered over every guest artist.
String relativePathFor(TrackTags t, {RelKind? kind, required String ext}) {
  final k = kind ??
      classifyRelease(
          album: t.album,
          artist: t.artist,
          albumArtist: t.albumArtist,
          totaalVolgensTags: t.trackTotal);
  final artist = t.artist.trim().isEmpty ? 'Onbekende artiest' : t.artist.trim();
  final num = t.trackNo > 0 ? t.trackNo.toString().padLeft(2, '0') : null;
  final sep = Platform.pathSeparator;

  switch (k) {
    case RelKind.single:
      return ['Singles', safeSeg(artist), safeSeg('${t.title}$ext')].join(sep);
    case RelKind.compilation:
      final va = _variousRe.hasMatch(artist) ? _variousArtists : artist;
      final file = num != null ? '$num - $artist - ${t.title}$ext' : '$artist - ${t.title}$ext';
      return ['Compilaties', safeSeg(va), safeSeg(t.album), safeSeg(file)].join(sep);
    case RelKind.album:
      final file = num != null ? '$num - ${t.title}$ext' : '${t.title}$ext';
      return ['Albums', safeSeg(artist), safeSeg(t.album), safeSeg(file)].join(sep);
  }
}

/// A track's identity for duplicate detection. Keeps version markers ("(Live)", "(Radio Edit)")
/// so ONLY true duplicates collapse — different versions stay separate, as the user asked.
String trackIdentity(String artist, String title) => '${normKey(artist)}|${normKey(title)}';

/// Wat er achter "feat." staat weghalen — de gastartiest is geen deel van de naam.
///
/// **Waarom dit nodig is.** Dezelfde opname heet bij de ene ripper `Drunk in Love` en bij de andere
/// `Drunk in Love (feat. JAY-Z)`; de artiest staat er soms als `Beyoncé` en soms als
/// `Beyoncé feat. Jay-Z`. Voor de vraag "heb ik dit al?" is dat hetzelfde nummer, maar op de tekst
/// vergeleken is het dat niet — en dan blijft de app zoeken naar een FLAC die al op schijf staat.
/// Geteld in Sabers bibliotheek op 29-08-2026: 22 bestanden met zo'n toevoeging.
///
/// Twee vormen, en bewust niet meer dan dat. Tussen haakjes mag ook "with" meetellen; los aan het
/// eind niet — "Sing With Me" zou dan zijn halve titel verliezen.
///
/// "Duet With" hoort er sinds 31-08-2026 bij. Gemeten op Beyoncé's *Dangerously In Love*: het
/// bestand heet "The Closer I Get To You (Duet With Luther Vandross)" en de persing schrijft "The
/// Closer I Get to You" — één haakje verschil, en het nummer stond op de albumpagina onder "Niet op
/// deze uitgave" terwijl het er wel degelijk op staat. Alleen ACHTER een haakje, dus "Duet" aan het
/// begin van een titel blijft gewoon staan.
String zonderFeat(String s) {
  final al = _featGeheugen[s];
  if (al != null) return al;
  final uit = s.replaceAll(_featHaakje, ' ').replaceAll(_featStaart, '').trim();
  if (_featGeheugen.length >= kNormGeheugenMax) _featGeheugen.clear();
  return _featGeheugen[s] = uit;
}

/// Onthouden, zoals [normKey]: gevraagd voor elk nummer, bij elke verversing.
final Map<String, String> _featGeheugen = {};

final _featHaakje = RegExp(
    r'[(\[]\s*(?:duet\s+)?(feat\.?|ft\.?|featuring|with|met)\b[^)\]]*[)\]]',
    caseSensitive: false);
final _featStaart = RegExp(r'\s+(feat\.?|ft\.?|featuring)\s+.+$', caseSensitive: false);

/// Haakjes die niets over de OPNAME zeggen, alleen over de uitgave of de mastering.
///
/// `(2017 Remaster)`, `(Album Version)`, `(Original Mix)` — dat is dezelfde opname, anders
/// afgewerkt of anders benoemd. `(Live)`, `(Radio Edit)`, `(Instrumental)` juist niet, en die
/// blijven dus staan.
///
/// Nadrukkelijk kort gehouden. Elke uitbreiding hier is een geval waarin de app straks zegt "die heb
/// je al" over een opname die je NIET hebt — en dan stopt hij met zoeken zonder dat iemand het merkt.
/// Dat is duurder dan te lang blijven zoeken.
final _neutraalMerk = RegExp(
    r'^(?:'
    r'(?:\d{4}\s+)?(?:digital(?:ly)?\s+)?re-?master(?:ed)?(?:\s+(?:version|\d{4}))?'
    r'|album\s+(?:version|mix)'
    r'|original\s+(?:mix|version)'
    r'|explicit(?:\s+version)?'
    r'|clean(?:\s+version)?'
    r'|bonus\s*track'
    r')$',
    caseSensitive: false);

/// De titel zonder die neutrale haakjes.
String zonderNeutraalMerk(String title) => title.replaceAllMapped(_bracketRe, (m) {
      final binnen = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
      return _neutraalMerk.hasMatch(binnen) ? ' ' : m.group(0)!;
    });

/// De sleutel voor de vraag **"heb ik deze opname al?"** — ruimer dan [trackIdentity].
///
/// Het verschil met [trackIdentity] is de bedoeling. Die beslist of twee bestanden DUBBEL zijn, en
/// daar hoort strengheid: wie te ruim vergelijkt gooit een opname weg die je wilde houden. Deze
/// beslist of de app mag ophouden met zoeken, en daar hoort ruimte — te streng betekent eeuwig jagen
/// op een FLAC die al op schijf staat.
///
/// Wat wél samenvalt: gastartiesten (`feat.`), en haakjes die alleen over de mastering of de uitgave
/// gaan. Wat niet: elke echte versie. `Trein (instrumentaal)` vervult de wens naar `Trein` nog steeds
/// niet.
String opnameSleutel(String artist, String title) {
  final a = normKey(zonderFeat(artist));
  final t = normKey(zonderNeutraalMerk(zonderFeat(title)));
  return '$a|$t';
}

/// Rank of an audio format — higher wins when two copies of the same track exist.
///
/// FLAC/ALAC/APE sit ABOVE WAV even though all four are lossless. WAV is uncompressed, so it is
/// always the bigger file and on size alone would evict a FLAC of the same audio — and it carries
/// no tags this app can write (the tag writer is FLAC-only), so a WAV that wins lands untagged and
/// scans as a nameless "Onbekende artiest" single. For a library headed to Roon a WAV is strictly
/// worse than the identical FLAC, so it never beats one.
///
/// New downloads no longer offer WAV at all — see [sortSoulseek], which drops it before anything gets
/// to choose. Ranking it low was not enough: where no FLAC was on offer a WAV still won, and won a
/// copy the app could never label. This ranking still matters for what is ALREADY on disk, which is
/// what the duplicate sweep compares.
int formatRank(String path) {
  const getagdVerliesvrij = {'.flac', '.ape', '.alac', '.wv', '.tta', '.tak', '.als', '.shn'};
  // Verliesvrij maar lastig: geen tags die deze app schrijft, en bij DSD ook nog eens gigantisch en
  // door lang niet elke speaker te spelen. Bewust ONDER FLAC, want anders wint een DSD-rip van vier
  // gigabyte op grootte van je FLAC en gooit hem weg — precies het omgekeerde van "beste kwaliteit".
  const lastigVerliesvrij = {'.wav', '.aiff', '.aif', '.aifc', '.dsf', '.dff'};
  final e = extensieVan(path);
  if (getagdVerliesvrij.contains(e)) return 4;
  if (lastigVerliesvrij.contains(e)) return 3;
  if (const {'.m4a', '.aac', '.ogg', '.oga', '.opus', '.mpc'}.contains(e)) return 2;
  return 1; // mp3 and friends
}

/// Which of two copies of the SAME track to keep. Format first, then stereo over surround, and
/// only then size.
///
/// The stereo rule matters because a 5.1 rip is always the bigger file: on size alone it would
/// evict a proper stereo master, both here and when tidying the downloads folder — the exact
/// opposite of "best quality" on a stereo system.
/// Wat [firstIsBetter] moet weten en niet uit een bestand kan lezen: welke bestanden de gebruiker
/// zelf koos, wat de echtheidsmeter van elk bestand zei, en welke bewezen kapot zijn.
///
/// Bestaat om deze afweging in een ISOLATE te kunnen draaien. Allebei die feiten staan in een kaart
/// in het geheugen (`vaste_keuze.dart`, `echtheid_oordelen.dart`), en een isolate begint met een lege
/// kopie van alle globale staat. Zonder dit zou daar élk bestand lezen als "niet gekozen, niet nep",
/// en dan vallen de twee regels weg die bóven de kwaliteitsgronden staan — stil, met een andere
/// winnaar als enig spoor.
///
/// Null betekent "vraag het de winkels zelf", en dat is wat elke aanroeper op de hoofdisolate doet. [nul]: wat de
/// nultoets zei (nultoets_meter.dart, `alleNultoetsen`) — zonder zou de isolate elke 24 bit als ongemeten zien.
typedef Voorkennis = ({
  Set<String> vast,
  Map<String, Echtheidsoordeel> oordelen,
  Set<String> kapot,
  Map<String, Nuluitkomst> nul,
});

/// Is [a] BEWEZEN beter dan [b]? Onwaar bij gelijk — dan blijft [b], wat er al stond, staan.
///
/// **De regel sinds 29-09-2026: eerst de bewezen kwaliteit ([vergelijkKwaliteit] in keuring.dart), en
/// alleen bij gelijk jouw eigen keuze en stereo boven surround.** Saber, bij Blood On The Dance Floor:
/// *"als er een slechtere binnenkomt dan wat ik heb moet die weg, en moet mijn betere kwaliteit die ik
/// al had blijven."* De oude volgorde was: jouw keuze, formaat, stereo, bewezen nep, en dan de
/// GROOTTE. Daardoor won een nooit gemeten 24/48 van een gemeten opgeschaalde 24/96 (ongemeten telde
/// als "niet nep"), en won bij gelijke muziek de grootste. Van de 95 bestanden in `_dubbel` hadden er
/// 47 een opvolger met lagere getallen op de badge.
///
/// **Wat er niet meer is: de grootte.** Een mp3 die naar FLAC is omgezet is vaak GROTER dan het
/// origineel (gemeten 76 MB tegen 34 MB), en een opgeschaalde 24/96 is groter dan dezelfde muziek als
/// cd. Alleen tussen twee lossy-bestanden van hetzelfde formaat telt ze nog: daar ís groter een hogere
/// bitrate.
///
/// **Jouw eigen keuze beslist bij gelijk, niet meer daarboven.** Hij stond bovenaan sinds Joe Dassin /
/// L'été indien, waar de handmatig gekozen 3:37 verloor van een 4:16 — op de grootte. Die grond is weg,
/// en twee kopieën die zo duidelijk verschillen in lengte worden bij het filen niet eens vergeleken
/// (zie `_duidelijkAndereLengte`). Maar een handmatig gekozen mp3 duwt je FLAC niet meer weg.
///
/// Hier en niet bij de aanroepers, want dit is het enige punt waar élke opruimweg langskomt: het filen
/// van een download, Opruimen, de dubbelveger per album en die over de hele bibliotheek.
bool firstIsBetter(File a, File b, {Voorkennis? kennis}) {
  final k = _kwaliteitenVan(a, b, kennis);
  final c = vergelijkKwaliteit(k.a, k.b);
  if (c != 0) return c > 0;
  // Bij gelijke stand wint een echte cd (16/44,1) van een kop die meer belooft dan bewezen is ([Kwaliteit.onbewezen]) —
  // ook als die cd nog niet schoon gemeten is, en ook tegen je eigen keuze (Saber, 04-12-2026: "CD blijft wel staan").
  if (k.a.onbewezen != k.b.onbewezen && _isCdKop(k.a.onbewezen ? b : a)) return !k.a.onbewezen;
  final va = kennis == null ? isVasteKeuze(a.path) : kennis.vast.contains(sleutelVoor(a.path));
  final vb = kennis == null ? isVasteKeuze(b.path) : kennis.vast.contains(sleutelVoor(b.path));
  if (va != vb) return va;
  final ma = _isMultichannelFile(a), mb = _isMultichannelFile(b);
  if (ma != mb) return mb; // the stereo one wins
  // Twee lossy-bestanden van hetzelfde formaat: daar is groter echt een hogere bitrate. Met een marge,
  // want een paar procent is een andere tag of een hoesje.
  if (formatRank(a.path) < 3 && formatRank(a.path) == formatRank(b.path)) {
    try {
      return a.lengthSync() > b.lengthSync() * 1.1;
    } catch (_) {
      return false;
    }
  }
  return false;
}

/// Een echte cd volgens de kop: 16 bit, 44,1 kHz.
bool _isCdKop(File f) {
  try {
    final kop = readFlacTags(f);
    return kop != null && kop.bitsPerSample == 16 && kop.sampleRate == 44100;
  } catch (_) {
    return false;
  }
}

/// Wat de keuring van [a] en [b] tegenover elkaar weet: wat de ene kopie over de muur van de andere bewijst
/// (21-10-2026, [metMuurBewijs]), en wat de nultoets zei als de diepte zou beslissen (27-10-2026, [metNultoets]). Op
/// één plek, zodat [whyBetter] nooit iets anders zegt dan [firstIsBetter] kiest.
({Kwaliteit a, Kwaliteit b, Nuluitkomst? nul}) _kwaliteitenVan(File a, File b, Voorkennis? kennis) {
  final oa = _oordeelVan(a, kennis), ob = _oordeelVan(b, kennis);
  var ka = metMuurBewijs(kwaliteitVan(a, kennis: kennis), oa, ob);
  var kb = metMuurBewijs(kwaliteitVan(b, kennis: kennis), ob, oa);
  // Een 24-bitkopie tot 48 kHz van een officiële winkel (TIDAL, Qobuz, HDtracks) is een bewezen studio ([soortBewijs]),
  // ook al kan de meter dat niet zien: die is niet [Kwaliteit.onbewezen]. Maar een muur rond 20 kHz blijft onbewezen,
  // ook van een winkel ([soortBewijs]). Alleen gelezen waar het beslist.
  if (ka.onbewezen != kb.onbewezen) {
    if (ka.onbewezen && ka.rate <= 48000 && !(oa?.isVermoedelijk ?? false) && _officieel(a)) ka = _bewezen(ka);
    if (kb.onbewezen && kb.rate <= 48000 && !(ob?.isVermoedelijk ?? false) && _officieel(b)) kb = _bewezen(kb);
  }
  if (ka.diep == kb.diep) return (a: ka, b: kb, nul: null);
  // Alleen nu: de sleutel leest de kop van beide bestanden, en de dubbelveger vraagt dit tienduizenden keren.
  final nul = ka.diep ? _nulVan(a.path, b.path, kennis) : _nulVan(b.path, a.path, kennis);
  return (a: metNultoets(ka, kb, nul), b: metNultoets(kb, ka, nul), nul: nul);
}

bool _officieel(File f) {
  try {
    return officieleBronUitTags(readFlacRawFields(f));
  } catch (_) {
    return false;
  }
}

Kwaliteit _bewezen(Kwaliteit k) => (
      klasse: k.klasse,
      rate: k.rate,
      formaat: k.formaat,
      diep: k.diep,
      bewerkt: k.bewerkt,
      kopLiegt: k.kopLiegt,
      schoon: k.schoon,
      onbewezen: false,
    );

Nuluitkomst? _nulVan(String diep, String plat, Voorkennis? kennis) =>
    kennis == null ? nultoetsUitslag(diep, plat) : kennis.nul[nulSleutel(diep, plat)];

/// Wat de keuring van dit bestand weet: formaat, de bemonstering uit de kop, het oordeel van de
/// echtheidsmeter en de decodeerproef. Zie [kwaliteitUit].
Kwaliteit kwaliteitVan(File f, {Voorkennis? kennis}) {
  final rang = formatRank(f.path);
  final kapot = kennis == null ? bekendKapot(f.path) : kennis.kapot.contains(f.path.toLowerCase());
  final o = _oordeelVan(f, kennis);
  return kwaliteitUit(
      verliesvrij: rang >= 3, kopRate: _kopRateVan(f), formaat: rang, oordeel: o, kapot: kapot);
}

/// Het oordeel van de echtheidsmeter over [f], uit de voorkennis of het oordelenbestand.
Echtheidsoordeel? _oordeelVan(File f, Voorkennis? kennis) =>
    kennis == null ? gemeten(f.path) : kennis.oordelen[echtheidSleutelVoor(f.path)];

/// De bemonstering uit de kop, of 0 als die niet te lezen is. Onthouden per (pad, tijd, grootte), om
/// dezelfde reden als [_surroundGeheugen]: de dubbelveger vraagt dit tienduizenden keren.
final Map<String, int> _rateGeheugen = {};

int _kopRateVan(File f) {
  String? sleutel;
  try {
    final st = f.statSync();
    sleutel = '${f.path}|${st.modified.millisecondsSinceEpoch}|${st.size}';
    final bewaard = _rateGeheugen[sleutel];
    if (bewaard != null) return bewaard;
  } catch (_) {/* niet te statten: gewoon lezen, en niets onthouden */}
  var rate = 0;
  try {
    final laag = f.path.toLowerCase();
    if (laag.endsWith('.flac')) {
      rate = readFlacTags(f)?.sampleRate ?? 0;
    } else if (laag.endsWith('.wv')) {
      rate = readWvKop(f)?.sampleRate ?? 0;
    }
  } catch (_) {/* onleesbaar: 0, en dat is "niets te bewijzen" */}
  if (sleutel != null) {
    if (_rateGeheugen.length > 4000) _rateGeheugen.clear();
    _rateGeheugen[sleutel] = rate;
  }
  return rate;
}

/// Why [keep] beat [drop], read off the same three grounds [firstIsBetter] decides on and in that
/// order — so the sentence can never say one thing while the choice says another.
String whyBetter(File keep, File drop) {
  String ext(File f) {
    final n = f.path;
    final i = n.lastIndexOf('.');
    return i < 0 ? '?' : n.substring(i + 1).toUpperCase();
  }

  // In dezelfde volgorde als [firstIsBetter] beslist, zodat de zin nooit iets anders zegt dan de keuze.
  final ok = _oordeelVan(keep, null);
  final k = _kwaliteitenVan(keep, drop, null);
  final kk = k.a, kd = k.b;
  final c = vergelijkKwaliteit(kk, kd);
  if (c != 0) {
    final zelfdeRate = kk.klasse != Klasse.hires || kk.rate == kd.rate;
    if (kk.klasse == kd.klasse && zelfdeRate && kk.diep && !kd.diep) {
      return '${ok?.gebruikteBits ?? 24} bits in gebruik boven 16 bit';
    }
    if (kk.klasse == kd.klasse && kd.bewerkt && !kk.bewerkt) {
      return 'het origineel boven een bewerkte kopie ervan (nultoets: dezelfde master, verzet in volume)';
    }
    if (kk.klasse == kd.klasse && kd.kopLiegt && !kk.kopLiegt) {
      final od = _oordeelVan(drop, null);
      return 'een eerlijke kopie boven een kop die liegt (${od == null ? 'opgeschaald' : waarom(od)})';
    }
    if (kk.klasse == kd.klasse && kd.onbewezen && !kk.onbewezen) {
      return 'een eerlijke kopie boven een kop die meer belooft dan bewezen is (geen echte hi-res of studio gemeten)';
    }
    if (k.nul == Nuluitkomst.lossy && kd.klasse == Klasse.uitLossy) {
      return '${kwaliteitZin(kk)} boven een gedecodeerde stream (nultoets: precies de voorloop van een aac-encoder '
          'achter)';
    }
    if (kk.klasse == kd.klasse) return '${ext(keep)} boven ${ext(drop)}';
    return '${kwaliteitZin(kk)} boven ${kwaliteitZin(kd)}';
  }
  if (kd.onbewezen && !kk.onbewezen && _isCdKop(keep)) {
    return 'een echte cd boven een kop die meer belooft dan bewezen is (geen echte hi-res of studio gemeten)';
  }
  if (isVasteKeuze(keep.path) != isVasteKeuze(drop.path)) {
    return isVasteKeuze(keep.path) ? 'door jou zelf gekozen' : 'jouw eigen keuze blijft staan';
  }
  if (_isMultichannelFile(keep) != _isMultichannelFile(drop)) return 'stereo boven surround';
  if (formatRank(keep.path) < 3 && formatRank(keep.path) == formatRank(drop.path)) {
    try {
      String mb(File f) => '${(f.lengthSync() / 1024 / 1024).toStringAsFixed(1)} MB';
      return 'hogere bitrate: ${mb(keep)} tegen ${mb(drop)}';
    } catch (_) {/* dan de algemene zin */}
  }
  if (k.nul != null && k.nul != Nuluitkomst.bron) {
    return 'gelijk (${kwaliteitZin(kk)}) — de 24 bits bewezen niets tegen de nultoets; wat er stond blijft staan';
  }
  return 'gelijk (${kwaliteitZin(kk)}) — wat er stond blijft staan';
}

/// De namen die surround verraden, één keer samengesteld.
///
/// Hij stond in de body van [surroundLabel], en dat was op de telefoon te VOELEN. Die functie hangt
/// in de rangschikking van de bronnenlijst, en die draait bij zevenduizend Soulseek-treffers
/// tienduizenden keren per keer tekenen. Een `RegExp` in een body wordt bij élke aanroep opnieuw
/// vertaald — precies het soort kosten dat nergens opvalt behalve als haperend scrollen.
final _surroundInNaam = RegExp(
    r'(\b5[\._ ]1\b|\b7[\._ ]1\b|surround|multi[\- ]?channel|quadraphonic|quad\b|atmos)',
    caseSensitive: false);

/// Wat een naam zegt over het aantal kanalen: `5.1`, `7.1`, `Atmos`, … of null voor gewoon stereo.
///
/// Een LABEL en geen ja/nee, want dit is bedoeld om te tonen. Bij een zoekresultaat is de naam alles wat
/// er is — Soulseek meldt het kanaalaantal niet — en dan is "5.1" een bruikbaar antwoord en "surround"
/// een vaag antwoord. Beide zijn beter dan het verschil niet zien.
///
/// **Dit is een aanwijzing, geen meting.** Een surroundbestand dat zichzelf niet zo noemt glipt hier
/// doorheen; pas als het bestand op schijf staat leest [_isMultichannelFile] het echte kanaalaantal uit
/// de FLAC-kop. Daarom staat die weg er nog steeds naast en gaat de naam alleen vóór als er niets beters
/// is.
String? surroundLabel(String naam) {
  final m = _surroundInNaam.firstMatch(naam);
  if (m == null) return null;
  final gevonden = m.group(0)!.toLowerCase();
  if (gevonden.startsWith('5')) return '5.1';
  if (gevonden.startsWith('7')) return '7.1';
  if (gevonden.startsWith('atmos')) return 'Atmos';
  if (gevonden.startsWith('quad')) return 'quad';
  return 'surround';
}

/// Surround by its own header, or by a release name that says so (covers non-FLAC too).
/// Onthouden wat er in een bestand stond, want dit kost een volledige FLAC-kopparse.
///
/// [firstIsBetter] roept dit voor BEIDE bestanden aan, en die draait in de binnenlus van
/// [redundantAlbums] — dat is elk kandidaat-albumpaar maal elk nummer, op de tekendraad, tijdens de
/// scan. `explainWinner` vraagt het daarna nog eens voor hetzelfde paar.
///
/// De sleutel is `(pad, mtime, grootte)` en niet alleen het pad: bij het opruimen wordt op hetzelfde
/// pad een ander bestand neergezet, en dan zou een geheugen op alleen het pad het oude antwoord
/// blijven geven — precies bij de beslissing welke kopie je houdt.
final Map<String, bool> _surroundGeheugen = {};

bool _isMultichannelFile(File f) {
  String? sleutel;
  try {
    final st = f.statSync();
    sleutel = '${f.path}|${st.modified.millisecondsSinceEpoch}|${st.size}';
    final bewaard = _surroundGeheugen[sleutel];
    if (bewaard != null) return bewaard;
  } catch (_) {/* niet te statten: gewoon lezen, en niets onthouden */}

  final tags = readFlacTags(f);
  final uit = tags != null && tags.channels > 0 ? tags.multichannel : surroundLabel(f.path) != null;
  if (sleutel != null) {
    // Een bovengrens, want dit is een geheugen voor de duur van de sessie en een opruimbeurt over een
    // grote bibliotheek mag geen map van tienduizenden regels achterlaten.
    if (_surroundGeheugen.length > 4000) _surroundGeheugen.clear();
    _surroundGeheugen[sleutel] = uit;
  }
  return uit;
}

/// What happened to a file we tried to file away.
enum Placement {
  moved, // filed in the tidy tree
  duplicate, // the same recording was already there and the better copy was kept
  stuck, // couldn't read or move it — still at its original path
}

class PlaceOutcome {
  final String path;
  final Placement how;

  /// Verving dit bestand een bestand dat er al lag (dat dan geparkeerd of gewist is)?
  ///
  /// Voor de radio: een nummer dat JOUW exemplaar opvolgde is geen radiobestand meer, en mag dus ook
  /// nooit door het opruimen van die radio weg. Gevonden in de review van 26-09-2026: een FLAC die je
  /// mp3 van hetzelfde nummer verving, gold als "door de radio gehaald".
  final bool verving;
  const PlaceOutcome(this.path, this.how, {this.verving = false});
}

/// Move [src] into the tidy tree under [root]. Returns the final path (or the original on
/// failure — never loses the file). If the SAME RECORDING is already there, the better copy wins
/// and the loser is dropped; a different recording that happens to tag identically (a live take,
/// a remix whose version marker only lives in the filename) is kept alongside it.
///
/// **[parkeerAltijd]: niets gaat de vuilnisbak in, ook het binnenkomende niet.** Voor de downloadweg
/// staat hij uit, en daar klopt dat: wat Soulseek net ophaalde en meteen verliest is afval van die
/// download. Maar [bergMapOp] bergt bestanden op die al op je schijf STONDEN — een torrent die je zelf
/// koos, of een los bestand dat "Opruimen" tegenkomt — en dan is elke verliezer van jou. Zonder deze
/// vlag hing het parkeren van de oude kopie aan [staatAl]: kwam de nieuwe via zijn eigen tags op
/// dezelfde plek terecht, dan werd de oude GEWIST. Nagespeeld op 19-09-2026: een APE-torrent (geen
/// leesbare looptijd, dus geen [staatAl]) voor een nummer dat al als FLAC in `Albums` stond — de FLAC
/// was weg, en niet in `_dubbel`.
Future<PlaceOutcome> placeFileDetailed(File src, String root,
    {RelKind? kind,
    TrackTags? tags,
    String? Function(String artist, String title, {int? seconds})? staatAl,
    bool parkeerAltijd = false,
    bool? parkeerBinnenkomend,
    bool vervangAltijd = false}) async {
  final t = tags ?? readTags(src);
  if (t == null) return PlaceOutcome(src.path, Placement.stuck);
  final base = src.uri.pathSegments.last;
  final ext = base.contains('.') ? base.substring(base.lastIndexOf('.')) : '';
  // A version marker lifted out of the peer's filename is useful when the filename is all we have,
  // and noise when we already know which track of which release this is. The candidate was matched
  // on title AND running time before it was ever downloaded, so a live take of a different length
  // never gets this far — which is the job _carryVersion was doing here.
  final named = t.isAuthoritative ? t : _carryVersion(t, base);
  final volledig = relativePathFor(named, kind: kind, ext: ext);

  // Heb je deze opname al? Dan gaat de nieuwe daar NAARTOE, en niet naar een map die uit zijn eigen
  // albumtag volgt.
  //
  // Dit is het verschil tussen opwaarderen en verzamelen. Een 24/192 van Thriller draagt `ALBUM =
  // Thriller`, terwijl de negen die je al hebt `ALBUM = Thriller (MFSL One Step)` dragen — twee uitgaves
  // volgens de tags, dus twee mappen, dus twee albums in de bibliotheek. En omdat de vervangingsregel
  // alleen binnen één map kijkt, kwam die er nooit aan te pas: het betere bestand landde ernaast en het
  // mindere bleef staan.
  //
  // Met dit ene lijntje valt alles op zijn plek. De bestemming wordt het bestaande bestand, waarna
  // [firstIsBetter] hieronder gewoon zijn werk doet: de hoogste resolutie blijft, de vorige gaat naar
  // `_dubbel` (nooit weg), en er komt geen tweede album bij.
  //
  // De prijs is echt en de aanroeper moet hem willen: twee persingen náást elkaar bewaren kan hiermee
  // niet meer op dit pad. Vandaar dat het een parameter is en geen vaste regel — alleen de downloadweg
  // geeft hem mee.
  // [staatAl] geeft het PAD van het bestand dat er al ligt, niet alleen de map. Dat verschil is de hele
  // reparatie. Met alleen de map werd de bestandsnaam alsnog uit de tags van de uploader afgeleid, en
  // die schrijft geen tracknummer -- dus kwam "Bailamos.flac" naast "10 - Bailamos.flac" te liggen. Twee
  // bestanden van hetzelfde nummer, want ze botsten nergens, en dan komt de vervangingsregel er nooit
  // aan te pas. Gemeten op Enrique: twee opwaarderingen die er netjes NAAST kwamen te staan.
  //
  // De extensie blijft die van de BRON: een FLAC die een mp3 opvolgt hoort .flac te heten, en dan vindt
  // [_sameTrackOtherFormat] hieronder de mp3 als de kopie die vervangen wordt.
  // De looptijd gaat mee, en dat is de hele reparatie van het gemelde Sting-geval. Zonder haar
  // beantwoordde de bibliotheek "ja, die heb je al" op niets meer dan artiest + titel, en dan werd de
  // bestemming het bestaande bestand — waarna de heropname als mindere dubbel van schijf verdween.
  final bestaand = staatAl?.call(named.artist, named.title, seconds: named.seconds);
  final elders = bestaand == null ? null : File(bestaand).parent.path;
  final rel = bestaand == null
      ? _reuseExistingFolders(root, volledig)
      : _zelfdeNaamAndereExtensie(bestaand, volledig);
  var dest = File(bestaand == null ? '$root${Platform.pathSeparator}$rel' : rel);
  if (dest.path == src.path) return PlaceOutcome(src.path, Placement.moved);
  try {
    await dest.parent.create(recursive: true);

    // [vervangAltijd]: jij koos deze kopie ("Deze houden" bij een klaargezette studio-, cd- of vinylkopie, Saber
    // 25-10-2026) — dan wint hij, ook van een kopie die op papier beter is (een vinylrip van 24/96 tegen jouw cd), en
    // telt een andere lengte niet: een vinylrip duurt vaak een paar seconden langer.
    bool newWins(File rival) => vervangAltijd || firstIsBetter(src, rival);

    // With an authority the destination path was built from the official tags, so it IS this
    // track's identity — a file already there can only be the same song, a better copy the sweep
    // found. Fuzzy-matching the peer's raw staging name against the clean filed name is what wrongly
    // read the two as different takes and dropped the upgrade beside the original as a "(2)".
    //
    // `elders != null` doet hetzelfde voor de tweede weg hierheen, en dát was het overgebleven gat.
    // Het staat er wanneer [staatAl] een bestaand bestand aanwees en `dest` daarnaartoe is gebogen
    // (zie hierboven): de bibliotheek heeft dan al gezegd dat dit die opname IS. Wie daarna alsnog de
    // bestandsnamen laat beslissen, laat een uploader beslissen — en die schrijft "(Remastered 2011)"
    // of "(Single Version)" waar jouw gefilede kopie kaal "02 - Titel.flac" heet. [_sameRecording]
    // leest dat als een andere opname, en dan gebeurt er iets ergers dan naast elkaar zetten: in die
    // tak blijft `losers` leeg, dus de oude kopie wordt NIET geparkeerd. Gemeld en nagegaan op
    // Rihanna — Where Have You Been, waar de slechte gewoon bleef staan met de goede ernaast als "(2)".
    // DE KLOK KRIJGT ALTIJD EEN STEM. Stond hier niet, en dat is precies waar het misging: met een
    // uitgave onder de download was `t.isAuthoritative` waar, dus was `same` waar, dus werd
    // [_sameRecording] — het enige dat naar de looptijd keek — nooit aangeroepen. Een heropname van
    // 3:47 verdween als "dubbel" van de plaat van 3:39.
    //
    // Alleen als BEIDE kanten een leesbare looptijd hebben en die duidelijk verschillen. Kan er niet
    // gemeten worden, dan blijft alles zoals het was — liever het oude gedrag dan een gok.
    bool same(File a, File b) =>
        vervangAltijd ||
        (!_duidelijkAndereLengte(a, b) && (t.isAuthoritative || elders != null || _sameRecording(a, b)));

    final parkeerIn = elders != null || parkeerAltijd ? '$root${Platform.pathSeparator}$parkeerMap' : null;
    // Het binnenkomende dat verliest: weg op de downloadweg, opzij als het al van jou was.
    // [parkeerBinnenkomend]: wie jouw verliezers wil parkeren maar zijn eigen download niet — de radio.
    // Een radiobestand dat verliest is afval van die radio, en in `_dubbel` ziet niemand het ooit nog.
    Future<void> ruimBinnenkomendOp() async {
      if (parkeerBinnenkomend ?? parkeerAltijd) {
        await _parkeer(src, '${parkeerIn!}${Platform.pathSeparator}$parkeerBinnenkomer');
      } else {
        await src.delete().catchError((_) => src);
      }
    }

    final losers = <File>[];
    if (await dest.exists()) {
      if (same(src, dest)) {
        if (!newWins(dest)) {
          final gone = src.parent.path;
          await ruimBinnenkomendOp();
          await pruneVacated(gone, root);
          return PlaceOutcome(dest.path, Placement.duplicate);
        }
        losers.add(dest);
      } else {
        dest = _sidestep(dest); // different take — both are worth keeping, so make room
      }
    } else {
      // The destination name carries the SOURCE's extension, so upgrading an MP3 to FLAC lands on
      // a DIFFERENT path — without this the two would sit side by side forever. Same track under
      // another extension counts as the copy being replaced.
      final rival = _sameTrackOtherFormat(dest);
      if (rival != null && same(src, rival)) {
        if (!newWins(rival)) {
          final gone = src.parent.path;
          await ruimBinnenkomendOp();
          await pruneVacated(gone, root);
          return PlaceOutcome(rival.path, Placement.duplicate);
        }
        losers.add(rival);
      }
    }
    final srcDir = src.parent.path;
    final loserDirs = [for (final l in losers) l.parent.path];
    // Parkeren als we NAAR een bestaand album zijn gestuurd: dan is de verliezer een bestand dat al in
    // de bibliotheek stond, en dat is van jou. Op de gewone downloadweg is de verliezer iets wat deze
    // download zelf net ophaalde, en dat mag gewoon weg — behalve met [parkeerAltijd], zie boven.
    final landed = await _install(src, dest, losers,
        parkeerIn: parkeerIn ?? '$root${Platform.pathSeparator}$parkeerMap');
    // Soulseek delivered the audio; the record's identity comes from here. Without this the file
    // sits under the right name in the right folder while its TAGS still say it is track 1 of
    // "The Essential Backstreet Boys" — and the tags are what the library and Roon actually read.
    //
    // En bij het vóégen bij een bestaand album: neem de albumnaam van de buren over. Dat is niet
    // cosmetisch. De bibliotheek groepeert op de ALBUM-tag en niet op de map, en elke peer schrijft een
    // andere: gemeten kwamen er voor Thriller drie varianten binnen -- "Thriller", "Thriller (MFSL One
    // Step)" en "Thriller (Epic, Mjj Productions - 88875143731, Eu)". Zonder dit staat het betere
    // bestand netjes in de goede map en tóch als apart album in beeld, wat precies de klacht was.
    //
    // Overgenomen van een buurbestand en niet van de uitgave die de download koos: het gaat erom dat
    // deze negen bij elkáár horen, en de buren zijn de enigen die weten onder welke naam dat is.
    await stampTags(File(landed), t);
    if (elders != null) {
      // Rechtstreeks die velden, en niet via [stampTags]: die schrijft met opzet niets als de tags
      // niet van een officiële uitgave komen, en die van een peer zijn dat nooit. Precies daarom hield
      // het binnengekomen bestand zijn eigen albumnaam en stond het album alsnog dubbel in beeld.
      //
      // TRACKTOTAL gaat mee om dezelfde reden, maar tegen een ander soort dubbel: de bibliotheek
      // splitst een album op dat getal zodra twee nummers hetzelfde tracknummer claimen. Een uploader
      // ripte van een andere persing en schrijft 11 of 17 waar jouw plaat 13 zegt, en dan breekt één
      // vervangen nummer de plaat in stukken. Zie [_burenZeggen].
      // En de ARTIEST, maar alleen als de buren dezelfde artiest VOLLEDIGER schrijven. De bibliotheek
      // groepeert ook op artiest, dus een bestand dat "Enrique" zegt tussen buren die "Enrique
      // Iglesias" zeggen blijft een eigen tegel — ook al staat het in de goede map met de goede
      // albumnaam. Gemeten op Escape: 7 nummers en 1.
      //
      // De dekkingstoets is de rem. Zonder die toets zou "Enrique Iglesias feat. Whitney Houston"
      // worden platgeslagen tot "Enrique Iglesias" en was je de gastcredit kwijt — een echte fout,
      // en eentje die je pas maanden later merkt.
      final buren = _burenZeggen(elders, landed);
      final velden = <String, String?>{
        if (buren.album != null) 'ALBUM': buren.album,
        if (buren.totaal != null) 'TRACKTOTAL': '${buren.totaal}',
        if (buren.totaal != null) 'TOTALTRACKS': '${buren.totaal}',
        if (buren.artiest != null && _naamDekt(buren.artiest!, named.artist)) 'ARTIST': buren.artiest,
      };
      if (velden.isNotEmpty) await writeTagFields(File(landed), velden);
    }
    // The folder the file came from, and the folder a replaced copy came from, are often empty now:
    // the per-peer staging folder always, and an album folder whose last track was superseded.
    for (final d in {srcDir, ...loserDirs}) {
      await pruneVacated(d, root);
    }
    return PlaceOutcome(landed, Placement.moved, verving: losers.isNotEmpty);
  } catch (_) {
    return PlaceOutcome(src.path, Placement.stuck); // cross-device or locked — the scan still finds it
  }
}

/// Write an official release's identity into a landed file. No-op unless [t] is authoritative.
///
/// FLAC and MP3, through [writeTagFields]. Both are rewritten by this app's own writers, which
/// rebuild only the tag and copy every other byte — the reason it is safe to do at all. Anything
/// else is left alone and lets its correct filename and folder speak, because the tag writers on
/// offer for those containers drop every field they do not model.
///
/// Runs in an isolate: parsing a stranger's file is exactly where a throw would otherwise leak the
/// handle and leave the track unmovable for the rest of the session.
Future<bool> stampTags(File f, TrackTags t) async {
  if (!t.isAuthoritative) return false;
  return writeTagFields(f, t.vorbisFields);
}

/// Write an explicit set of Vorbis fields into a FLAC. A null value deletes that field.
///
/// The same writer [stampTags] uses; the difference is that the caller says what the fields are
/// instead of deriving them from a release. Undoing a rewrite needs exactly that: it has to be able
/// to put back "this field was not here", which no [TrackTags] can express.
///
/// Runs in an isolate: parsing a stranger's file is exactly where a throw would otherwise leak the
/// handle and leave the track unmovable for the rest of the session.
/// [waarom] krijgt, als het misgaat, één zin in gewone taal. Zonder dat verdween de reden hier in
/// een `catch (_)`, en bleef er op het scherm "3 niet gelukt" over — terwijl het commentaar bij die
/// melding beloofde dat je zou weten waaróm. Een bestand dat openstaat in een andere speler en een
/// bestand op een volle schijf zijn heel verschillende problemen, en alleen het eerste los je op
/// door iets dicht te doen.
Future<bool> writeTagFields(
  File f,
  Map<String, String?> fields, {
  void Function(String)? waarom,
}) async {
  final path = f.path;
  final mp3 = path.toLowerCase().endsWith('.mp3');
  if (!mp3 && !path.toLowerCase().endsWith('.flac')) {
    waarom?.call('alleen FLAC en MP3 worden geschreven');
    return false;
  }
  try {
    // The one place the format is decided, because it is also the one place undoing goes through.
    // Both writers keep the same promise: rebuild only the tag, copy every other byte, land through
    // a temporary file, and refuse rather than guess.
    // De trace komt mee terug uit de isolate. Zonder hem zei elke weigering "herkende de tag niet", ook
    // een bestand dat gewoon openstond of op alleen-lezen stond (21-11-2026, en controle 06-12-2026).
    final (gelukt, redenen) = await Isolate.run(() {
      final r = <String>[];
      final ok = mp3
          ? writeMp3Fields(File(path), fields, trace: r.add)
          : writeFlacFields(File(path), fields, trace: r.add);
      return (ok, r);
    })
        // Dertig seconden is ruim: een volledige herschrijving van 723 MB op 32/384 -- het grootste
        // dat hier binnenkomt -- gemeten op 3 seconden. Dit kapt een vastgelopen schrijver af, geen
        // eerlijke kopie.
        .timeout(const Duration(seconds: 30));
    // De schrijver zegt zelf nee. Dat is geen uitzondering maar een oordeel: hij weigert liever dan
    // te gokken op een tag die hij niet begrijpt.
    if (!gelukt) {
      waarom?.call(redenen.isEmpty ? 'de schrijver herkende de tag in dit bestand niet' : redenen.join('; '));
    }
    return gelukt;
  } on TimeoutException {
    waarom?.call('het schrijven liep vast en is na 30 seconden afgekapt');
    return false;
  } catch (e) {
    waarom?.call(schrijffoutUitleg(e));
    return false; // the file is still filed correctly; only its tags stayed as they were
  }
}

/// Een schrijffout in gewone taal, en met wat eraan te doen valt.
///
/// De drie die werkelijk voorkomen staan er met naam bij. De rest valt terug op wat het besturings-
/// systeem zei -- lelijk, maar nog altijd oneindig veel meer dan niets.
String schrijffoutUitleg(Object e) {
  if (e is FileSystemException) {
    final code = e.osError?.errorCode;
    // 32 op Windows (ERROR_SHARING_VIOLATION) en 16 op macOS/Linux (EBUSY, "resource busy"): een
    // ander programma houdt het bestand vast. Verreweg de gewoonste, en de enige die je zelf oplost.
    if (code == 32 || code == 16) {
      return 'het bestand is in gebruik door een ander programma';
    }
    if (code == 13 || code == 5) return 'geen toestemming om dit bestand te wijzigen';
    if (code == 28) return 'geen ruimte meer op de schijf';
    if (code == 2) return 'het bestand staat er niet meer';
    final os = e.osError?.message.trim() ?? '';
    final bericht = e.message.trim();
    // Allebei leeg kan: `FileSystemException('')` bestaat. Dan liever de kale uitzondering dan een
    // lege melding — want leeg is precies de stand waar dit ding vanaf moest.
    if (bericht.isEmpty && os.isEmpty) return '$e';
    if (os.isEmpty) return bericht;
    return bericht.isEmpty ? os : '$bericht: $os';
  }
  return '$e';
}

/// For callers that only care where the file ended up.
Future<String> placeFile(File src, String root, {RelKind? kind, TrackTags? tags}) async =>
    (await placeFileDetailed(src, root, kind: kind, tags: tags)).path;

/// Carry a version marker from the source filename into the title, when the tags dropped it.
///
/// Uploaders write "(Live Version)" in the filename while the title tag stays plain, so filing a
/// track purely by its tags throws that away — and then the live take and the studio take want the
/// exact same destination. Keeping the marker in the name means they simply land side by side,
/// it's obvious in Explorer which is which, and a second copy of that same live take still
/// recognises its twin.
TrackTags _carryVersion(TrackTags t, String filename) {
  final title = t.title.toLowerCase();
  final extra = versionMarkers(filename).where((m) => !title.contains(m)).toList()..sort();
  if (extra.isEmpty) return t;
  return TrackTags(
    title: '${t.title} (${extra.join(') (')})',
    artist: t.artist,
    album: t.album,
    trackNo: t.trackNo,
  );
}

/// Words that mark a filename as a particular VERSION of a track.
///
/// Met meervouden sinds 30-09-2026: de regel wordt tegen losse woorden gehouden, dus "Remixes",
/// "Sessions" en "Demos" glipten erdoor terwijl ze precies hetzelfde zeggen als hun enkelvoud.
final _versionWordRe = RegExp(
    r'\b(live|remix(es|ed)?|rmx|edits?|extended|radio|demos?|instrumentals?|ac+ap+ell?a|acoustic|reprise|'
    r'unplugged|versions?|mix(es)?|remaster(ed)?|alternate|alt take|sessions?|karaoke|dub|bonus|'
    r'single|club|original|mono|stereo)\b');
/// Dezelfde woorden, maar dan als SLOT van een naam — zie de staartregel in [versionBrackets].
final _versionWordEindeRe = RegExp(
    r'\b(live|remix|rmx|edit|extended|radio|demo|instrumental|ac+ap+ell?a|acoustic|reprise|'
    r'unplugged|version|mix|remaster(ed)?|alternate|session|karaoke|dub|bonus|'
    r'single|club|original|mono|stereo)$');

/// De laatste staart achter " - ", zonder haakjes en zonder nog een streepje erin.
final _streepStaartRe = RegExp(r'\s[-–]\s([^-–()\[\]]{1,60})$');

final _bracketRe = RegExp(r'[(\[]([^)\]]{1,60})[)\]]');
final _partRe = RegExp(r'\b(?:part|pt\.?)\s*(\d+|[ivx]+)\b', caseSensitive: false);

/// Het deelnummer in een titel, Romeins of Arabisch, altijd als hetzelfde getal.
///
/// Gemeten op Rihanna's Loud: MusicBrainz schrijft "Love the Way You Lie (Part II)" en het bestand
/// heet "Love the Way You Lie, Pt. 2" -- zelfde nummer, allebei 4:56 -- en die twee hielden elkaar
/// buiten de deur omdat het ene merk "part 2" heette en het andere niets.
String? _partNumber(String s) {
  final m = _partRe.firstMatch(s);
  if (m == null) return null;
  final ruw = m.group(1)!.toLowerCase();
  final arabisch = int.tryParse(ruw);
  if (arabisch != null) return arabisch > 0 ? '$arabisch' : null;
  const waarde = {'i': 1, 'v': 5, 'x': 10};
  var totaal = 0, hoogste = 0;
  for (var i = ruw.length - 1; i >= 0; i--) {
    final v = waarde[ruw[i]];
    if (v == null) return null;
    if (v < hoogste) {
      totaal -= v;
    } else {
      totaal += v;
      hoogste = v;
    }
  }
  return totaal > 0 ? '$totaal' : null;
}

/// De titel zonder alles wat een VERSIE aanduidt: de versie-haakjes en een "Part 2" of "Pt. II".
///
/// Voor het vergelijken van títels. Merken worden apart vergeleken, dus ze ook nog in de woorden
/// laten staan straft hetzelfde verschil twee keer af -- en dat is genoeg om een treffer te missen.
String withoutVersionText(String title) {
  var out = title;
  for (final merk in versionBrackets(title)) {
    out = out.replaceAll(
        RegExp('[(\\[]\\s*${RegExp.escape(merk)}\\s*[)\\]]', caseSensitive: false), ' ');
  }
  return out.replaceAll(_partRe, ' ');
}

/// Bracketed woorden die GEEN versie aanduiden maar juist de gewone albumopname.
///
/// "(Album Version)" betekent letterlijk: de versie die op het album staat. Een catalogus schrijft
/// die zelden mee, een ripper vaak wel, en dat verschil liet de plaat er onvolledig uitzien.
///
/// Gemeten over de hele bibliotheek: Rihanna's Loud verloor er drie nummers aan ("What's My Name?
/// (Album Version)" tegen een kale rij) en "Te Amo" één, met dezelfde looptijd aan beide kanten. Het
/// omgekeerde komt ook voor -- daar staat het merk juist op de UITGAVE en niet op het bestand.
///
/// **"(Main Version)" hoort er ook bij**, gevonden bij het doorlichten van de hele bibliotheek op
/// 05-09-2026. Britney Spears' *Blackout* komt bij de winkels als "Gimme More (Main Version)",
/// "Piece of Me (Main Version)", "Radar (Main Version)" — de gewone plaatopname, met een etiket dat
/// alleen bestaat om hem van de remixen te onderscheiden. De persing noemt ze kaal, dus stonden ze
/// alle drie onder "Niet op deze uitgave".
///
/// Bewust alleen dit. "single version", "original mix" en "club mix" schelen ook maar een woord en
/// zijn wel degelijk andere opnames; "album" en "main" zijn de enige woorden die de standaardversie
/// aanwijzen. En bewust NIET "main mix": in dansmuziek is dat juist één specifieke mix naast de
/// radio-edit en de dub — zie "Los Chicanos (Main Mix)" in diezelfde doorlichting.
const _geenEchtMerk = {'album version', 'album mix', 'main version'};

/// Elk haakje dat over een VERSIE gaat, ook de haakjes die geen onderscheid maken.
///
/// [versionMarkers] zeeft de nep-merken hieruit weg, want die mogen twee opnames niet scheiden. De
/// titelvergelijking wil ze juist allemaal kwijt: "(Album Version)" hoort niet bij de naam van het
/// nummer, dus het mag ook niet meewegen in hoeveel woorden twee titels delen.
Set<String> versionBrackets(String filename) {
  final base = filename.toLowerCase().replaceAll(RegExp(r'\.[a-z0-9]{2,5}$'), '');
  final out = <String>{};
  for (final m in _bracketRe.allMatches(base)) {
    final seg = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_versionWordRe.hasMatch(seg)) out.add(seg);
  }
  // **Een merk achter een STREEPJE is hetzelfde merk.** Gevonden op 05-09-2026: Usher's *More* stond
  // twee keer in de bibliotheek, als "More (RedOne Jimmy Joker remix)" en "More - RedOne Jimmy Joker
  // Remix", 219 en 220 seconden — één opname, twee schrijfwijzen. `_sameTake` vergelijkt de merken
  // van de BESTANDSNAAM, zag aan de ene kant één merk en aan de andere kant geen, en hield ze dus
  // uit elkaar als "twee verschillende snits".
  //
  // Alleen de LAATSTE staart, en die moet ÉINDIGEN op een versiewoord. Dat laatste is de rem: op een
  // verzamelplaat heet elk bestand "NN - Artiest - Titel", en een titel als "Club Mix Anthem" bevat
  // wel versiewoorden maar is er geen merk. "- Radio Edit", "- Original Mix", "- Extended Version"
  // eindigen er wél op.
  final staart = _streepStaartRe.firstMatch(base);
  if (staart != null) {
    final seg = staart.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (seg.split(' ').length <= 5 && _versionWordEindeRe.hasMatch(seg)) out.add(seg);
  }
  return out;
}

/// The version markers a filename claims: `D.A.N.C.E. (Live Version).flac` → `{live version}`.
/// Only bracketed segments that actually contain a version word count, so noise like `(2021)`,
/// `(WWW)` or `[PMEDIA]` doesn't masquerade as a different take.
/// De titel zonder de haakjes die GEEN andere opname aanwijzen — en met alle andere er nog in.
///
/// Voor het HERKENNEN van een opname die je al hebt. `Escape (Album Version)` en `Escape` zijn
/// hetzelfde nummer; `Escape (Live)` en `Escape` niet. Die eerste gelijkstelling ontbrak, en dat is
/// duurder dan het klinkt: [LibraryStore.recordingElsewhere] vond het bestaande bestand niet, dus
/// wist de downloadweg niet dat er iets te VERVANGEN viel, en kwam de betere kopie ernaast te liggen
/// als een tweede album. Gemeten op Enrique's Escape: twee tegels, 7 nummers en 1.
///
/// Bewust via [versionMarkers] en niet met een eigen zeef. Die functie kent het verschil tussen een
/// echt merk en een nepmerk al; hier wordt alleen zijn oordeel gebruikt. Staat er ook maar één echt
/// merk in de titel, dan blijft de titel ongemoeid — liever een treffer mislopen dan twee verschillende
/// opnames op één hoop.
String withoutFakeVersion(String title) =>
    versionMarkers(title).isEmpty ? withoutVersionText(title) : title;

Set<String> versionMarkers(String filename) {
  final out = versionBrackets(filename).where((s) => !_geenEchtMerk.contains(s)).toSet();
  final base = filename.toLowerCase().replaceAll(RegExp(r'\.[a-z0-9]{2,5}$'), '');
  final deel = _partNumber(base);
  if (deel != null) out.add('part $deel');
  return out;
}

/// Beeldmateriaal, geen muziek: media waarvan de nummers nooit als audiobestand op je schijf staan.
///
/// **Gevonden bij het doorlichten van de bibliotheek op 05-09-2026.** Boyzone's *Back Again... No
/// Matter What* is een cd van 17 nummers MÉT een dvd van 14 clips — dezelfde liedjes, als video. De
/// app telde die dvd-rijen gewoon mee, dus stond er "1 van 31 nummers · 30 ontbreken" op het scherm
/// en dook elk nummer twee keer op in de tracklijst. Thunderdome *The Best Of '98* deed hetzelfde
/// met een VHS erbij: 86 rijen, waarvan een flink deel video.
///
/// Erger dan alleen een verkeerd getal: die videorijen dragen dezelfde titels, dus ze maakten van
/// een gewone plaat een plaat met "twee gelijknamige rijen" — precies het geval waarin alleen de
/// looptijd nog beslist welk bestand waar hoort.
///
/// **"DVD-Audio" hoort er NIET bij**, en dat is de reden dat een FORMAAT op `dvd-video` vergeleken
/// wordt en niet op `dvd`: van een DVD-Audio rip je wel degelijk muziek.
const _beeldFormaten = {'dvd-video', 'dvdvideo', 'vhs', 'blu-ray', 'bluray', 'video', 'vcd', 'umd'};

/// De medium-namen zoals ze VOOR EEN POSITIE staan: "DVD-3", "VHS-7", "Blu-ray 2".
///
/// Losser dan [_beeldFormaten], en dat kan niet anders — een positie schrijft "DVD" en zegt er niet
/// bij of het een DVD-Video of een DVD-Audio is. Dat verschil komt van de uitgave zelf, en daarom
/// mag [isBeeldPositie] alléén gebruikt worden op een uitgave die zegt dat er beeld bij zit; zie
/// `DiscogsEdition.beeldErbij`. Zonder die voorwaarde zou een DVD-Audio zijn muziek kwijtraken.
const _beeldPrefixen = {'dvd', 'vhs', 'video', 'blu-ray', 'bluray', 'vcd', 'umd'};

/// Wijst deze positie ("DVD-3", "VHS-7") naar een beeldmedium, gegeven dat de uitgave beeld bevat?
bool isBeeldPositie(String positie) {
  final p = positie.trim().toLowerCase();
  final i = p.indexOf(RegExp(r'[-–\s]'));
  if (i <= 0) return false;
  // Het cijfer dat een medium nummert hoort er niet bij: "cd1" is "cd", "dvd2" is "dvd".
  var kop = p.substring(0, i).replaceAll(RegExp(r'\d+$'), '');
  // "blu-ray 2" heeft zijn streepje IN de naam; dan is de eerste streep niet de scheiding.
  if (p.startsWith('blu-ray')) kop = 'blu-ray';
  return _beeldPrefixen.contains(kop);
}

/// Draagt dit formaat ("DVD-Video", "VHS") beeld en geen geluid?
bool isBeeldFormaat(String formaat) {
  final f = formaat.trim().toLowerCase().replaceAll(' ', '');
  return _beeldFormaten.contains(f);
}

/// Dezelfde lijst zonder de beeldrijen — tenzij er dan niets overblijft.
///
/// Die uitzondering is het halve werk. Een uitgave die ALLEEN een dvd is (een concertregistratie)
/// zou anders helemaal geen tracklijst meer hebben, en dan verdwijnt er informatie in plaats van
/// dat er ruis weggaat. Beter een lijst met beeld erin dan geen lijst.
List<T> zonderBeeld<T>(List<T> rijen, String Function(T) positieVan) {
  final audio = [
    for (final r in rijen)
      if (!isBeeldPositie(positieVan(r))) r,
  ];
  return audio.isEmpty ? rijen : audio;
}

/// True when [a] becomes [b] by changing, adding or removing a single character.
bool _eenTekenApart(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  if (a.length == b.length) {
    var afwijkend = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i] && ++afwijkend > 1) return false;
    }
    return afwijkend == 1;
  }
  final lang = a.length > b.length ? a : b, kort = a.length > b.length ? b : a;
  var i = 0, j = 0, overgeslagen = 0;
  while (i < lang.length && j < kort.length) {
    if (lang[i] == kort[j]) {
      i++;
      j++;
      continue;
    }
    if (++overgeslagen > 1) return false;
    i++;
  }
  return true;
}

/// Are these two version markers the same marker, allowing for one slip of the finger?
///
/// Gemeten op Technotronic's "Trip on This (The Remixes)": de persing schrijft "(Morales Spinster
/// mix)" en de rip "(Morales Spineter Mix)" -- één letter -- en daarmee meldde de plaat nummer 2 als
/// ontbrekend terwijl het bestand er vlak onder stond als "niet op deze uitgave". Twee keer hetzelfde
/// nummer op één scherm, één keer als gat en één keer als weeskind.
///
/// Alleen binnen woorden die lang genoeg zijn om een typfout te herkennen: "mix" tegen "remix" en
/// "edit" tegen "mix" blijven verschillende markeringen, en dat is precies waar het vergelijken van
/// markeringen voor bestaat. Een radio-edit wordt hier nooit de albumversie.
bool _zelfdeMerk(String a, String b) {
  if (a == b) return true;
  final aw = a.split(' '), bw = b.split(' ');
  if (aw.length != bw.length) return false;
  for (var i = 0; i < aw.length; i++) {
    if (aw[i] == bw[i]) continue;
    if (aw[i].length < 6 || bw[i].length < 6) return false;
    if (!_eenTekenApart(aw[i], bw[i])) return false;
  }
  return true;
}

/// Dragen deze twee titels DEZELFDE versiemerken? "(radio edit)" aan de ene kant en niets aan de
/// andere betekent twee verschillende opnames, hoe erg de woorden ook op elkaar lijken.
///
/// **Stond in `completeness.dart` en hoort hier.** Nepmerken worden al door [versionMarkers]
/// weggezeefd, dus "Escape (Album Version)" en "Escape" komen hier als gelijk uit; "Escape (Live)"
/// en "Escape" niet.
///
/// **Waarom het verhuisd is.** [matchOfficial] had deze regel NIET, en dat is precies de fout die
/// Saber op 05-09-2026 zag: de nummeringsdialoog stelde voor om zijn "Dip It Low" (de albumversie)
/// te koppelen aan "Dip It Low (Full Intention Dub)" — drie van de zes woorden is 0,50, plus 0,25
/// omdat de looptijden toevallig dichtbij lagen, en dat haalt de drempel van 0,55. Twee functies met
/// een eigen antwoord op "is dit hetzelfde nummer?", terwijl de doc-comment van [matchOfficial]
/// nota bene belooft dat er maar één antwoord is. Nu is dat ook zo.
bool zelfdeVersiemerken(String a, String b) {
  final x = versionMarkers(a), y = versionMarkers(b);
  if (x.length != y.length) return false;
  // Elk merk aan de ene kant moet zijn EIGEN tegenhanger aan de andere kant vinden, anders zouden
  // twee bijna-gelijke merken allebei op dezelfde partner kunnen matchen.
  final over = y.toList();
  for (final m in x) {
    final i = over.indexWhere((n) => _zelfdeMerk(m, n));
    if (i < 0) return false;
    over.removeAt(i);
  }
  return true;
}

/// Wijst de versie-aanduiding in [titel] naar de UITGAVE waar dit bestand in ligt?
///
/// **Het gemelde geval.** Op *My Songs* van Sting heet nummer 7 "Fields of Gold (My Songs
/// Version)" — een heropname uit 2019, niet de plaat uit 1993. Op Soulseek heet dat bestand bij
/// iedereen gewoon `07 Fields of Gold.flac`, want bínnen dat album is er niets om van te
/// onderscheiden. Het onderscheid zit in de MAP: `Sting - My Songs (2019)`.
///
/// [fileOffersTitle] keek alleen naar de bestandsnaam, en dan is "(My Songs Version)" drie woorden
/// die het bestand niet heeft. Zo werd juist de goede kopie geweigerd, en bleef alleen de gewone
/// versie over — precies waar de gebruiker nooit aan de heropname geraakte.
///
/// **Waarom dit veilig is en niet alles doorlaat.** Er wordt niet gezegd "haakjes tellen niet mee".
/// Er wordt gezegd: het merk moet de map BENOEMEN. Van "my songs version" blijft na het generieke
/// woord ("version") "my songs" over, en die woorden moeten dan in het pad staan. Bij "Fields of
/// Gold (Live)" blijft er niets over om te bewijzen, dus die gaat hier NIET doorheen — en dat hoort,
/// want een live-opname is een andere opname, waar hij ook ligt.
///
/// De looptijd blijft er in [fileOffersTitle] achteraan als tweede slot: een heropname uit 2019 en
/// de plaat uit 1993 lopen zelden even lang.
bool versieVolgtUitMap(String titel, String pad) => _merkWijstNaar(
    titel, fileWords(pad.substring(0, pad.length - baseName(pad).length).replaceAll(_padScheiding, ' ')));

/// Mag de titel van een PERSING die van jouw eigen bestand vervangen?
///
/// **Het gemelde geval.** "Nummering overnemen" liet dit zien:
///
/// ```
/// 7 → 7   Fields Of Gold (My Songs Version)  →  Fields Of Gold
/// 9 → 9   Shape Of My Heart (My Songs Version)  →  Shape Of My Heart
/// ```
///
/// Het nummer klopte al (7 blijft 7); het énige wat er veranderde was dat er informatie van af
/// ging. En dat is geen kleinigheid: zodra jouw bestand "Fields Of Gold" heet, zoekt de app daarop,
/// vindt hij de plaat uit 1993, en schrijft "Tags gelijktrekken" die kale titel ook nog in het
/// bestand zelf.
///
/// **Waarom de koppeling wél goed is en alleen het hernoemen niet.** [matchOfficial] paart deze
/// twee terecht — het ís nummer 7 van deze plaat. Maar hij paart met [wordSim], en die deelt door
/// de KÓRTSTE van de twee woordenlijsten: `{fields, of, gold}` zit volledig in
/// `{fields, of, gold, my, songs, version}`, dus de score is 1,0 en de drie extra woorden kosten
/// niets. Wat er ontbrak is niet een betere koppeling maar een regel over wie de titel mag zijn.
///
/// **De regel.** Draagt jouw titel een versiemerk dat de persing niet heeft, dan blijft jouw titel
/// staan. Een persing beschrijft één uitgave; dat hij een nummer kaal noemt betekent niet dat jouw
/// kopie dat ook is. De andere kant op mag wél: heeft de persing een merk dat jij niet hebt, dan is
/// dat nieuwe informatie en neem je hem over.
///
/// Nepmerken tellen niet mee — zie [versionMarkers] en `_geenEchtMerk`: "(Album Version)" mag
/// gewoon verdwijnen, want dat is precies wat een albumversie is.
String titelNaOvername(String vanJou, String? vanPersing) {
  final hunne = vanPersing?.trim() ?? '';
  if (hunne.isEmpty) return vanJou;
  // Een gastenlijst is geen VERSIEmerk — er staat geen "live", "remix" of "edit" in, dus
  // [versionMarkers] ziet er niets in en de persing won. Zo werd "Lose Control (feat. Ciara and
  // Fat Man Scoop)" gewoon "Lose Control", en daarmee verdween wie er meezingt uit het bestand.
  // Dezelfde schade als bij een versiemerk: er wordt daarna op die kale titel gezocht.
  //
  // De spelling van de persing is nog steeds beter, dus die wint — de gasten gaan er weer achter.
  final gasten = featStaart(vanJou);
  if (gasten.isNotEmpty && featStaart(hunne).isEmpty) {
    return '${titelNaOvername(titleWithoutFeat(vanJou), hunne)} $gasten';
  }
  final mijne = versionMarkers(vanJou);
  if (mijne.isEmpty) return hunne;
  // Alles wat ik zeg en zij niet: dan verliest de overname informatie, en dat mag niet.
  final hunMerken = versionMarkers(hunne);
  return mijne.every(hunMerken.contains) ? hunne : vanJou;
}

/// Noemt de versie-aanduiding in [titel] de UITGAVE waar het nummer op staat?
///
/// Hetzelfde oordeel als [versieVolgtUitMap], maar tegen een albumtitel in plaats van een pad.
/// "Fields of Gold (My Songs Version)" op de plaat *My Songs* is geen ruis van de catalogus maar de
/// identiteit van de opname: het zégt dat dit de heropname van dat album is. "Rock with You (Single
/// Version)" op *Off the Wall* noemt de plaat níét, en is wél ruis.
///
/// Zie [_preferOfficialTracklist] in `main.dart`: dat verschil bepaalt of de titel van de catalogus
/// vervangen mag worden door die van de persing.
bool versieNoemtDeUitgave(String titel, String album) => _merkWijstNaar(titel, fileWords(album));

/// Wijzen ALLE versie-merken in [titel] naar iets dat in [woorden] staat?
///
/// Van "my songs version" blijft na het generieke woord ("version") "my songs" over, en díé woorden
/// moeten er zijn. Bij "live" of "radio edit" blijft er niets over om naar te wijzen — dan is het
/// antwoord nee, en dat hoort: een live-opname is een andere opname, waar hij ook staat.
bool _merkWijstNaar(String titel, Set<String> woorden) {
  final merken = versionMarkers(titel);
  if (merken.isEmpty || woorden.isEmpty) return false;
  for (final merk in merken) {
    final rest = fileWords(merk).where((w) => !_versionWordRe.hasMatch(w)).toSet();
    if (rest.isEmpty) return false;
    if (!rest.every(woorden.contains)) return false;
  }
  return true;
}

/// Spreken de looptijden van deze twee bestanden elkaar tegen?
///
/// Alleen `true` als er aan BEIDE kanten een looptijd te lezen valt én die verder uit elkaar liggen
/// dan [sameRecordingSlack]. Is er niets te meten, dan is het antwoord `false` en verandert er niets
/// aan het oude gedrag: dit is een veto, geen oordeel.
///
/// Het staat los van [_sameRecording] omdat het op een ander moment moet spreken. Die functie wordt
/// overgeslagen zodra er een officiële uitgave onder de download hangt; deze niet.
bool _duidelijkAndereLengte(File a, File b) {
  final da = readFlacTags(a)?.duration, db = readFlacTags(b)?.duration;
  if (da == null || db == null) return false;
  return (da - db).abs() > const Duration(seconds: sameRecordingSlack);
}

/// Are these two files the same RECORDING (as opposed to two takes of the same song)?
///
/// The FILENAME decides first, because that is where the difference usually survives: an uploader
/// writes "(Live Version)" in the name while the title tag stays plain "D.A.N.C.E.". Two files
/// claiming different versions are different recordings even if they happen to run equally long.
/// Only when the names claim the same thing does the duration break the tie.
bool _sameRecording(File a, File b) {
  final ma = versionMarkers(a.uri.pathSegments.last);
  final mb = versionMarkers(b.uri.pathSegments.last);
  if (!_setEquals(ma, mb)) return false;
  final da = readFlacTags(a)?.duration, db = readFlacTags(b)?.duration;
  if (da == null || db == null) return true; // can't tell — fall back to the old dedup behaviour
  return (da - db).abs() <= const Duration(seconds: sameRecordingSlack);
}

/// How far two files of one title may drift and still be one recording.
///
/// Tighter than the [matchAlbumTracks] tolerance on purpose: that one compares a file against a
/// catalogue entry that may describe a different pressing, while this compares two files a user
/// actually holds. Rips of one master differ by a second or two; a radio edit and the album cut
/// differ by far more, and collapsing those loses music. Shared so the library and the filer
/// cannot answer the same question differently.
const sameRecordingSlack = 5;

bool _setEquals(Set<String> a, Set<String> b) => a.length == b.length && a.every(b.contains);

/// Zie `audioformaten.dart`: deze vraag wordt op één plek beantwoord, niet op vijf.
final _audioExts = audioExtensies;

/// The same track already filed under a DIFFERENT extension, if there is one.
///
/// Matched on the name with its leading track number stripped, so "06 - Telephone.mp3" and
/// "1-06 - Telephone.flac" still recognise each other — rips disagree about disc prefixes.
/// Only ever matches ACROSS formats: within one format two files named alike are a two-disc set
/// repeating a title, and deleting one of those would lose a track.
File? _sameTrackOtherFormat(File dest) {
  final sep = Platform.pathSeparator;
  final parent = Directory(dest.path.substring(0, dest.path.lastIndexOf(sep)));
  final destName = dest.path.split(sep).last;
  final wanted = trackNameKey(destName);
  final destExt = _extOf(destName);
  if (wanted.isEmpty) return null;
  try {
    for (final e in parent.listSync(followLinks: false)) {
      if (e is! File || e.path == dest.path) continue;
      final name = e.path.split(sep).last;
      final ext = _extOf(name);
      if (!_audioExts.contains(ext) || ext == destExt) continue;
      if (trackNameKey(name) == wanted) return e;
    }
  } catch (_) {/* folder not there yet */}
  return null;
}

String _extOf(String filename) {
  final dot = filename.lastIndexOf('.');
  return dot < 0 ? '' : filename.substring(dot).toLowerCase();
}

/// A filename reduced to just the track: extension gone, a leading "06 - " / "1-06. " gone,
/// then normalised. Empty when nothing but a number remains.
///
/// The track number is only stripped when a SEPARATOR follows it. An earlier version allowed a
/// second run of digits there, which silently ate numbers belonging to the title: "10 - 99
/// Problems" collapsed to "problems" and so matched an unrelated "05 - Problems" — and the
/// caller deletes what it matches.
String trackNameKey(String filename) {
  final dot = filename.lastIndexOf('.');
  var stem = dot > 0 ? filename.substring(0, dot) : filename;
  stem = stem.replaceFirst(RegExp(r'^\s*(?:\d{1,2}[-.])?\d{1,3}\s*[-._]\s*'), '');
  return normKey(stem);
}

/// Namen om te proberen als [naam] in de doelmap al bezet is, van beste naar minst mooie.
///
/// **Waar dit vandaan komt.** Een torrent wordt PLAT uitgepakt: alle gekozen bestanden gaan naar één
/// map, met alleen hun eigen bestandsnaam. Bij één album gaat dat goed. Bij een verzamelbox, een
/// dubbel-cd of een discografie niet: die heet bij elke schijf opnieuw `01 - ….flac`, en `rename`
/// schrijft zonder één woord over het vorige heen. Je koos honderd nummers, er stonden er twaalf, en
/// nergens stond dat er iets was overschreven — alle taken meldden "klaar".
///
/// Vandaar de MAPNAAM als eerste uitwijk: `CD2 - 01 - Poupée de cire.flac` zegt nog waar het vandaan
/// komt, wat `01 - Poupée de cire (2).flac` niet doet. Pas als die ook bezet is gaat het tellen.
///
/// Zuiver, en de aanroeper toetst zelf wat er vrij is — het verschilt per weg hoe je een naam
/// vastlegt: een verhuizing kan kijken of hij bestaat, een download die naast tien andere loopt moet
/// hem vastleggen vóór hij begint.
Iterable<String> vrijeNamen(String naam, {String submap = ''}) sync* {
  yield naam;
  final dot = naam.lastIndexOf('.');
  final stam = dot > 0 ? naam.substring(0, dot) : naam;
  final ext = dot > 0 ? naam.substring(dot) : '';
  final map = submap.trim();
  if (map.isNotEmpty) yield '$map - $stam$ext';
  for (var n = 2; n < 100; n++) {
    yield map.isEmpty ? '$stam ($n)$ext' : '$map - $stam ($n)$ext';
  }
}

/// `03 - D.A.N.C.E..flac` → `03 - D.A.N.C.E. (2).flac`, first free number.
File _sidestep(File dest) {
  final p = dest.path;
  final dot = p.lastIndexOf('.');
  final stem = dot > 0 ? p.substring(0, dot) : p;
  final ext = dot > 0 ? p.substring(dot) : '';
  for (var n = 2; n < 50; n++) {
    final f = File('$stem ($n)$ext');
    if (!f.existsSync()) return f;
  }
  return dest;
}

/// Rewrite the FOLDER parts of [rel] to match folders that already exist, when they differ only
/// in spelling. A second spelling of an artist ("Beyoncé" after "Beyonce") would otherwise build
/// a parallel tree next to the first, splitting one artist over two folders.
/// The filename itself is left alone — two files are not the same file.
String _reuseExistingFolders(String root, String rel) {
  final sep = Platform.pathSeparator;
  final parts = rel.split(sep);
  var dir = root;
  for (var i = 0; i < parts.length - 1; i++) {
    final wanted = normKey(parts[i]);
    if (wanted.isEmpty) continue;
    try {
      for (final e in Directory(dir).listSync(followLinks: false)) {
        if (e is! Directory) continue;
        final name = e.path.split(sep).last;
        if (name != parts[i] && normKey(name) == wanted) {
          parts[i] = name; // an existing folder means the same thing — use it
          break;
        }
      }
    } catch (_) {/* folder doesn't exist yet — nothing to reuse */}
    dir = '$dir$sep${parts[i]}';
  }
  return parts.join(sep);
}

/// Put [src] at [dest] and only then drop the copies it supersedes.
///
/// Order matters: deleting first and moving second means a failed move (locked file, disk full)
/// leaves you with NEITHER — the copy you had is gone and the new one is stranded in staging.
/// De albumnaam die de buren in deze map dragen, of null als er niets te leren valt.
///
/// De bibliotheek groepeert op de ALBUM-tag en niet op de map. Landt er een bestand in een map waar de
/// rest een andere albumnaam heeft, dan staat het als apart album in beeld — hoe netjes het op schijf
/// ook staat. Gemeten kwamen er voor Thriller drie varianten binnen: "Thriller", "Thriller (MFSL One
/// Step)" en "Thriller (Epic, Mjj Productions - 88875143731, Eu)".
///
/// De meest vóórkomende naam wint, niet de eerste die we tegenkomen: bij een album dat half vervangen
/// is, hoort de meerderheid te beslissen en niet de alfabetische volgorde.
/// Het pad van [bestaand], maar met de extensie van [bron].
///
/// Zo landt een FLAC die een mp3 opvolgt op `10 - Bailamos.flac` naast `10 - Bailamos.mp3`, waar
/// [_sameTrackOtherFormat] hem herkent als dezelfde opname in een ander formaat en de mp3 laat wijken.
/// Was de extensie die van het bestaande bestand, dan zou een FLAC als `.mp3` worden weggeschreven --
/// een bestand dat over zichzelf liegt, en dat is erger dan het probleem.
String _zelfdeNaamAndereExtensie(String bestaand, String bron) {
  String ext(String p) {
    final i = p.lastIndexOf('.');
    final s = p.lastIndexOf(Platform.pathSeparator);
    return i > s ? p.substring(i) : '';
  }

  final e = ext(bron);
  if (e.isEmpty) return bestaand;
  final i = bestaand.lastIndexOf('.');
  final s = bestaand.lastIndexOf(Platform.pathSeparator);
  return i > s ? '${bestaand.substring(0, i)}$e' : '$bestaand$e';
}

/// Wat de buren in deze map over hun plaat zeggen: onder welke NAAM ze staan, en van hoeveel nummers
/// hun uitgave is.
///
/// Die tweede is er later bij gekomen, en niet voor de sier. De bibliotheek splitst een album zodra
/// twee nummers hetzelfde tracknummer claimen én een verschillend TRACKTOTAL opgeven — zie
/// `LibraryStore.editionSplit`. Dat is een goede regel: zo blijven twee echte persingen uit elkaar.
///
/// Maar bij het VERVANGEN van een nummer werkt hij averechts. De betere kopie komt van een willekeurige
/// uploader, en die ripte van een andere persing: hij zegt 11 of 17 waar jouw plaat 13 zegt. Eén zo'n
/// bestand is genoeg om het album in drieën te breken. Gemeten op Backstreet's Back: 12 nummers onder
/// "13 nummers", 1 onder "11 nummers" en 2 onder "17 nummers" — drie tegels van één plaat.
///
/// Het gaat er hier niet om van welke persing dit bestand kwam, maar bij welke plaat het hoort. De buren
/// zijn de enigen die dat weten, en de meerderheid beslist — bij een half vervangen album hoort niet de
/// toevallige eerste te winnen.
/// Dekt [ruimer] de naam [smaller] volledig, op hele woorden?
///
/// "Enrique Iglesias" dekt "Enrique", maar "Amy" wordt niet gedekt door "Amy Winehouse" andersom te
/// lezen — daar zou je de ene artiest voor de andere aanzien. Hele woorden dus, met spaties eromheen.
///
/// Staat hier en niet in library.dart, waar `LibraryStore._artistCovers` hetzelfde doet: dit bestand
/// zit LAGER in de stapel, library.dart importeert organize.dart en andersom zou een kring worden.
/// Dezelfde reden als bij [parkeerMap].
bool _naamDekt(String ruimer, String smaller) {
  final a = ' ${ruimer.toLowerCase().trim()} ';
  final b = ' ${smaller.toLowerCase().trim()} ';
  return b.trim().isNotEmpty && a.contains(b);
}

({String? album, int? totaal, String? artiest}) _burenZeggen(String map, String zelf) {
  final namen = <String, int>{};
  final totalen = <int, int>{};
  final artiesten = <String, int>{};
  var buren = 0;
  try {
    for (final f in Directory(map).listSync().whereType<File>()) {
      if (f.path == zelf) continue;
      final tags = readTags(f);
      if (tags != null) buren++;
      final naam = tags?.album.trim() ?? '';
      if (naam.isNotEmpty) namen[naam] = (namen[naam] ?? 0) + 1;
      final art = tags?.artist.trim() ?? '';
      if (art.isNotEmpty) artiesten[art] = (artiesten[art] ?? 0) + 1;
      // Voor het TOTAAL rechtstreeks de FLAC-lezer, want [readTags] geeft een [TrackTags] terug en die
      // draagt alleen titel, artiest, album en tracknummer -- `trackTotal` staat daar altijd op 0. Dat
      // is geen bug in TrackTags: dat type beschrijft wat er GESCHREVEN mag worden bij het opbergen.
      // Hier wordt gelezen, en dan is de volledige kop de juiste bron.
      final totaal = readFlacTags(f)?.trackTotal ?? 0;
      if (totaal > 0) totalen[totaal] = (totalen[totaal] ?? 0) + 1;
    }
  } catch (_) {
    return (album: null, totaal: null, artiest: null); // map niet te lezen: alles blijft zoals het was
  }
  return (
    album: namen.isEmpty ? null : namen.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    totaal: totalen.isEmpty ? null : totalen.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    // De ARTIEST alleen bij een STEVIGE meerderheid, en dat is hier strenger dan bij de albumnaam.
    // Een albumnaam die afwijkt is hooguit lelijk; een artiestnaam die afwijkt verandert onder wiens
    // naam je muziek staat. Unanimiteit alleen is te zwak: `_burenZeggen` slaat het bestand zelf over,
    // dus in een map met twee nummers is één buur per definitie unaniem. Vandaar de ondergrens.
    artiest: (buren >= 3 && artiesten.length == 1) ? artiesten.keys.single : null,
  );
}

/// Waar een kopie heen gaat die het aflegt tegen een betere: opzij, niet weg.
///
/// Staat hier en niet in library.dart omdat dit bestand lager in de stapel zit — library.dart
/// importeert organize.dart, andersom zou een kring worden. `dupeFolder` daar wijst hierheen, zodat er
/// één naam is en niet twee die kunnen gaan verschillen.
const parkeerMap = '_dubbel';

/// Onder [parkeerMap]: wat BINNENKWAM en verloor van wat er al stond.
///
/// **Waarom apart, en niet gewoon in `_dubbel`.** Vanaf 29-09-2026 kan er iets teruggezet worden uit
/// `_dubbel` ([zetGeparkeerdeTerug]): een kopie van jou die ten onrechte werd vervangen. Maar een
/// binnenkomer die verloor is nooit van jou geweest — die terugzetten zou de keuring precies omdraaien.
/// In één map zijn de twee niet uit elkaar te houden; in twee mappen wel, en je ziet het zelf ook in de
/// Verkenner.
const parkeerBinnenkomer = 'binnengekomen';

/// Onder [parkeerMap]: wat de keuring tegenhield omdat het kapot is. Zelfde reden als hierboven.
const parkeerAfgekeurd = 'afgekeurd';

/// [f] opzij zetten in [parkeerIn], onder een vrije naam, en het pad teruggeven. Nooit overschrijven:
/// twee verliezers met dezelfde bestandsnaam zijn twee bestanden.
Future<String> _parkeer(File f, String parkeerIn) async {
  final naam = f.uri.pathSegments.last;
  await Directory(parkeerIn).create(recursive: true);
  var doel = File('$parkeerIn${Platform.pathSeparator}$naam');
  for (var n = 2; await doel.exists(); n++) {
    doel = File('$parkeerIn${Platform.pathSeparator}($n) $naam');
  }
  return _move(f, doel);
}

/// [parkeerIn] is waar een verliezer heen gaat. Hij moet er zijn: een verliezer is een bestand dat al in
/// je bibliotheek stond, en dat wordt nooit gewist — zie hieronder.
Future<String> _install(File src, File dest, List<File> losers, {required String parkeerIn}) async {
  if (losers.isEmpty) return _move(src, dest);
  // Land beside the target first, so nothing is destroyed until the new file is really here.
  final tmp = File('${dest.path}.incoming');
  final landed = await _move(src, tmp);
  for (final l in losers) {
    // De versies van wat verliest (versies.dart) horen voortaan bij wat het vervangt: het is dezelfde opname, alleen
    // beter. Vóór het parkeren — daarna staat het anker in _dubbel, en daar hoort geen versie bij.
    versies.verhuisAnker(l.path, dest.path);
    try {
      // Wat de app zelf net binnenhaalde en meteen weer verloor, mag weg -- dat is afval van deze
      // download. Maar een bestand dat AL in de bibliotheek stond is van de gebruiker, en dat wordt
      // geparkeerd in plaats van gewist: de mindere gaat naar `_dubbel`, nooit de vuilnisbak in.
      // Hier stond "zo werkt Opruimen ook", en dat klopte niet: Opruimen gaf geen [parkeerIn] mee en
      // wiste dus. Sinds 19-09-2026 geeft [bergMapOp] — ook de weg van Opruimen — `parkeerAltijd`.
      //
      // En sinds 29-09-2026 nooit meer wissen, op geen enkele weg. Op de gewone Soulseek-weg gaf
      // `placeFileDetailed` geen parkeermap mee als de bibliotheek het nummer niet herkende maar er wél
      // een bestand op de doelplek of in een ander formaat naast lag — en dan werd dát gewist.
      await _parkeer(l, parkeerIn);
    } catch (_) {/* couldn't remove the old copy — the new one still lands */}
  }
  try {
    await voorVerplaatsen?.call([landed, dest.path]);
  } catch (_) {/* zie [voorVerplaatsen] */}
  try {
    final at = (await File(landed).rename(dest.path)).path;
    // Deze hernoeming loopt NIET langs [_move] — het is de laatste stap van "eerst ernaast landen, dan
    // pas op zijn plek". De markering van een handmatige keuze hangt aan het pad en zou anders op het
    // tijdelijke `.incoming` blijven staan, waar hij niets meer beschermt. Zelfde voor de meting.
    herNoemVasteKeuze(landed, at);
    herNoemOordeel(landed, at);
    herNoemSoort(landed, at);
    return at;
  } catch (_) {
    // Het hernoemen lukte niet (een virusscanner, een speler die het oude bestand vasthield). Dan via
    // [_move], met herhalen en kopiëren: een bestand dat op `.incoming` blijft staan ziet de scan
    // NIET — dat is geen audio-extensie — en de verliezer is dan al weg.
    try {
      return await _move(File(landed), dest);
    } catch (_) {
      return landed;
    }
  }
}

/// Move with a couple of retries, then a copy+delete fallback.
/// A freshly downloaded file often gets touched briefly by something else on the machine — a
/// virus scanner, the search indexer, a music server watching the folder — and a rename that
/// lands in that window fails outright. Giving up there strands the track in staging.
///
/// Public because merging an album moves files that have been sitting in the library for months,
/// where that same window is if anything wider: the player may hold one open, and a plain rename
/// that loses the race would leave half a record moved.
Future<String> moveWithRetry(File src, File dest) => _move(src, dest);

/// [f] opzij in [parkeerIn] (meestal `_dubbel`), onder een vrije naam. Nooit overschrijven, nooit wissen.
Future<String> parkeer(File f, String parkeerIn) => _parkeer(f, parkeerIn);

/// Zoals [moveWithRetry], maar ZONDER terugval op kopiëren: lukt hernoemen niet (een speler houdt het bestand open), dan
/// null — en staat alles zoals het stond. Voor wie een nummer opzij zet om er iets anders op zijn plek te leggen (een
/// versie, versie_opbergen.dart): met een kopie zou het origineel blijven staan, en dan staat er straks twee keer iets.
Future<String?> verplaatsZonderKopie(File src, File dest) async {
  try {
    return await _move(src, dest, kopie: false);
  } on FileSystemException {
    return null;
  }
}

/// Een geparkeerde kopie terugzetten op de plek van wat er nu staat; wat er nu staat gaat opzij.
///
/// [geparkeerd] staat in `_dubbel`, [huidig] is de kopie die hem verving. Dit is het omgekeerde van een
/// vervanging en net zo omkeerbaar: [huidig] gaat naar [parkeerIn] — nooit weg — en wie hem terug
/// wil, kan dat met deze zelfde functie.
///
/// Waarom het er is: op 29-09-2026 bleek dat de lossless-wens Sabers opgeschaalde 24/96-kopieën van
/// Blood On The Dance Floor had ingeruild voor eerlijke 24/48 en 24/44,1 — niets beter, maar hij las
/// het als "in mindere kwaliteit", en onder de regel van die dag ([firstIsBetter]) was geen van die
/// ruilen gebeurd.
///
/// De naam wordt die van [huidig] met de extensie van [geparkeerd]: een FLAC die een WavPack opvolgt
/// heet .flac, op de plek waar de WavPack stond. En net als bij [placeFileDetailed] neemt hij de
/// albumnaam van de buren over, anders staat hij in de goede map en tóch als apart album in beeld.
/// Geeft het nieuwe pad, of null als het niet lukte — dan staat alles zoals het stond.
Future<String?> zetGeparkeerdeTerug(File geparkeerd, File huidig, {required String parkeerIn}) async {
  String ext(String p) {
    final naam = p.split(Platform.pathSeparator).last;
    return naam.contains('.') ? naam.substring(naam.lastIndexOf('.')) : '';
  }

  final h = huidig.path;
  final stam = ext(h).isEmpty ? h : h.substring(0, h.length - ext(h).length);
  final doel = File('$stam${ext(geparkeerd.path)}');
  if (!await geparkeerd.exists() || !await huidig.exists()) return null;
  // Staat er onder de nieuwe naam al iets anders, dan is dat niet de kopie die hem verving.
  if (doel.path != h && await doel.exists()) return null;
  final elders = huidig.parent.path;
  final String opzij;
  // De versies van wat er nu staat, horen bij wat terugkomt (versies.dart) — zoals bij een vervanging ([_install]).
  versies.verhuisAnker(h, doel.path);
  try {
    opzij = await _parkeer(huidig, parkeerIn);
  } catch (_) {
    return null;
  }
  try {
    final landed = await _move(geparkeerd, doel);
    final buren = _burenZeggen(elders, landed);
    final eigen = readTags(File(landed));
    final velden = <String, String?>{
      if (buren.album != null) 'ALBUM': buren.album,
      if (buren.totaal != null) 'TRACKTOTAL': '${buren.totaal}',
      if (buren.totaal != null) 'TOTALTRACKS': '${buren.totaal}',
      if (buren.artiest != null && eigen != null && _naamDekt(buren.artiest!, eigen.artist))
        'ARTIST': buren.artiest,
    };
    if (velden.isNotEmpty) await writeTagFields(File(landed), velden);
    return landed;
  } catch (_) {
    // Terug zoals het was: jouw huidige kopie weer op haar plek.
    try {
      await _move(File(opzij), huidig);
    } catch (_) {/* staat dan in _dubbel; niets is weg */}
    return null;
  }
}

/// Wordt afgewacht vlak voordat een muziekbestand van pad verandert ([_move], en de laatste stap van
/// [_install]). Gelijk volume (luidheid_veger.dart) laat dan een lopende meting op dat bestand los:
/// Windows houdt een bestand vast zolang ffmpeg het open heeft, en dan faalt de rename drie keer,
/// kopieert [_move] en blijft het origineel stil staan. Gezet in `main.dart`.
Future<void> Function(List<String> paden)? voorVerplaatsen;

Future<String> _move(File src, File dest, {bool kopie = true}) async {
  try {
    await voorVerplaatsen?.call([src.path]);
  } catch (_) {/* een meting mag het verplaatsen nooit tegenhouden */}
  // De bescherming van een handmatige keuze hangt aan het PAD, en dit is de enige plek in de app waar
  // een muziekbestand van pad verandert. Zonder deze regel gold zo'n keuze precies één keer: het filen
  // van een download verplaatst het bestand van de landingsmap naar `Albums/…`, en daarna wees de
  // lijst naar iets wat er niet meer is. Dezelfde reden dat de bescherming zelf in [firstIsBetter]
  // zit: één doorgang die niet te vergeten is.
  void volgMee(String naar) {
    herNoemVasteKeuze(src.path, naar);
    // En studio, cd of vinyl (kopiesoort.dart): na het opbergen weet niets anders nog waar hij vandaan kwam.
    herNoemSoort(src.path, naar);
    // En een versie, of het anker van versies (versies.dart).
    versies.herNoem(src.path, naar);
    // De meting hangt ook aan het pad, en om precies dezelfde reden: zonder dit geldt een
    // echtheidsmeting maar één keer, want het filen verplaatst het bestand.
    herNoemOordeel(src.path, naar);
    // En de decodeerproef: zonder dit wordt elk bestand na het filen opnieuw gedecodeerd.
    herNoemIntegriteit(src.path, naar);
  }

  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final at = (await src.rename(dest.path)).path;
      volgMee(at);
      return at;
    } catch (_) {
      if (attempt < 2) await Future.delayed(Duration(milliseconds: 250 * (attempt + 1)));
    }
  }
  if (!kopie) throw FileSystemException('niet te hernoemen (in gebruik?)', src.path);
  // Still no: copy instead, and only drop the original once the copy is safely in place.
  await src.copy(dest.path);
  try {
    await src.delete();
  } catch (_) {/* copy stands; the staging leftover gets cleaned up later */}
  volgMee(dest.path);
  return dest.path;
}

/// Result of tidying a folder.
class TidyReport {
  int moved = 0, duplicates = 0, skipped = 0, afgekeurd = 0;

  /// Wat er met elk bestand gebeurde, onder het pad waar het vandaan kwam.
  ///
  /// Voor de downloadlijst. Daar stond na een torrent "Klaar" onder elk nummer, ook onder het nummer
  /// dat meteen naar `_dubbel` ging omdat je het al beter had — en dan zie je pas weken later dat het
  /// er niet staat. Sinds 29-09-2026 zegt de lijst per nummer wat de keuring besliste.
  final Map<String, String> uitkomst = {};

  /// De paden die de keuring tegenhield (zie `keur` bij [bergMapOp]). Ook als het parkeren daarna
  /// mislukte: wie opruimt wat er nog in de map ligt, moet weten dat deze er NIET uit mogen.
  final Set<String> tegengehouden = {};

  @override
  String toString() => '$moved verplaatst · $duplicates dubbel opgeruimd · $skipped overgeslagen'
      '${afgekeurd > 0 ? ' · $afgekeurd afgekeurd' : ''}';

  /// Wat de keuring besliste, in één regel voor een melding op het scherm. Leeg als er niets was.
  String get keuringZin => [
        if (moved > 0) '$moved opgeborgen',
        if (duplicates > 0) '$duplicates had je al minstens even goed',
        if (afgekeurd > 0) '$afgekeurd afgekeurd (kapot)',
        if (skipped > 0) '$skipped niet op te bergen',
      ].join(' · ');
}

/// Re-file every loose audio file under [downloadsRoot] into the tidy tree, and remove exact
/// duplicates (same artist+title, keeping the best format/size). Only ever touches files
/// INSIDE [downloadsRoot] — the user's own collection elsewhere is never moved.
Future<TidyReport> tidyDownloads(String downloadsRoot) async {
  final report = await bergMapOp(downloadsRoot, downloadsRoot);
  // Sweep up the now-empty folders left behind.
  await sweepEmptyFolders(downloadsRoot);
  return report;
}

/// Alle muziek in [map] opbergen in de nette boom onder [downloadsRoot] — wat [tidyDownloads] voor
/// de hele downloadmap doet, maar dan voor één download.
///
/// **Waarom dit bestaat.** Een Soulseek-nummer wordt bij binnenkomst meteen opgeborgen, via
/// [placeFileDetailed], en komt dus in dezelfde albummap te staan als een eerdere kopie — waar
/// [firstIsBetter] kiest welke blijft. Een torrent werd NOOIT opgeborgen: hij bleef liggen in
/// `DebridMusic Downloads\<torrentnaam>\`, tot iemand in Instellingen op "Opruimen" drukte. Daardoor
/// kwamen de twee nooit tegenover elkaar te staan, in geen van beide richtingen.
///
/// Gemeten op 17-09-2026. James Blunt — 1973 kwam die ochtend als torrent binnen in een eigen map
/// met de torrentnaam, náást de plaat waar hij bij hoort — een identieke 24/96 van wat er al lag.
/// Culture Beat — Mr. Vain lag sinds 14-09 als schone 24/192 in `DebridMusic Downloads\Culture
/// Beat\`, terwijl in `Albums\` de Soulseek-kopie bleef staan die als opgeblazen gemeten was.
///
/// Dat laatste bestand lost dit NIET op, en dat hoort erbij: het heeft geen enkele tag, dus
/// [placeFileDetailed] weet niet waar het heen moet en laat het liggen. Een getagde torrent — en dat
/// is het gewone geval — wordt wél opgeborgen.
///
/// Wat hier NIET gebeurt, en dat is met opzet: twee uitgaven samenvoegen. [placeFileDetailed]
/// vergelijkt alleen binnen dezelfde albummap, dus een Deluxe Edition vervangt de gewone plaat niet.
/// Dat is dezelfde grens die [tidyDownloads] al trok nadat hij een live-opname had weggegooid omdat
/// de studioversie dezelfde artiest en titel droeg.
/// Hoe lang dit nummer duurt volgens zijn eigen kop, of null als dat er niet uit te halen valt.
///
/// FLAC uit STREAMINFO, WavPack uit zijn blokkop, MP3 uit zijn Xing/Info/VBRI-blok of — bij een
/// vaste bitsnelheid — uit de eerste framekop ([readMp3Duur], dat bij twijfel null geeft). De rest
/// levert null, en dat is een antwoord: zie [bergMapOp] voor wat er dan NIET gebeurt. Een schatting uit
/// de bestandsgrootte zou er hier juist een gok van maken, en een gok die "dit is dezelfde opname" zegt
/// kost een bestand.
///
/// **MP3 kwam er op 29-09-2026 bij**, bij de proef met een mp3-torrent van Blood On The Dance Floor. Van
/// de dertien mp3's hield de keuring er negen tegen, maar vier kwamen tóch je bibliotheek in, náást de
/// FLAC die je al had: "02 - Morphine.mp3" naast "Morphine (feat. Slash).flac". Zonder looptijd vraagt
/// [bergMapOp] de bibliotheek niet waar de opname al staat, en dan beslist alleen de bestandsnaam.
int? looptijdInSeconden(File f) {
  final laag = f.path.toLowerCase();
  Duration? d;
  try {
    if (laag.endsWith('.flac')) d = readFlacTags(f)?.duration;
    if (laag.endsWith('.wv')) d = readWvKop(f)?.duration;
    if (laag.endsWith('.mp3')) d = readMp3Duur(f);
  } catch (_) {
    return null;
  }
  if (d == null || d.inMilliseconds <= 0) return null;
  return (d.inMilliseconds / 1000).round();
}

///
/// **[keur]: eerst de keuring, dan pas de bibliotheek.** Geeft hij een reden terug, dan gaat het bestand
/// naar `_dubbel` en niet de bibliotheek in. De torrentweg geeft hier de decodeerproef mee: een afgekapte
/// FLAC kwam tot 29-09-2026 gewoon binnen, want tot dan toe keek niemand of een bestand wel héél was.
/// Een keuring die zelf faalt (een uitzondering) houdt niets tegen — niet weten is niet afkeuren.
///
/// [alsVersie] (versies.dart): is dit een andere versie van wat er al ligt ([bestaand]) — een vinylrip naast je cd —,
/// dan bergt die het op als versie en zegt wat er gebeurde; null: geen versie, en de gewone weg beslist.
Future<TidyReport> bergMapOp(String map, String downloadsRoot,
    {String? Function(String artist, String title, {int? seconds})? staatAl,
    bool Function(String pad)? slaOver,
    Future<String?> Function(File f)? keur,
    Future<bool> Function(File f)? alGehad,
    Future<String?> Function(File f, String bestaand)? alsVersie}) async {
  final report = TidyReport();
  final dir = Directory(map);
  if (!await dir.exists()) return report;

  final audio = audioExtensies;
  final files = <File>[];
  final sep = Platform.pathSeparator;
  await for (final e in dir.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final p = e.path.toLowerCase();
    final dot = p.lastIndexOf('.');
    if (dot < 0 || !audio.contains(p.substring(dot))) continue;
    // **De werkmappen van de app zelf zijn geen los bestand.** Dezelfde drie die de scanner overslaat
    // (`_scanTags` in library.dart): wat in `_inkomend` staat komt nog binnen, wat in de torrentmap
    // staat deelt aria2 nog uit, en `_dubbel` is het vangnet. "Opruimen" loopt met deze functie over
    // de hele downloadmap, en liep dus ook dáárdoor. Gemeten op 19-09-2026: 185 bestanden in
    // `_dubbel`, 8 in `_inkomend`, 10 in `_torrentwerk`. Een geparkeerde kopie die nog steeds verloor,
    // werd tot en met 3.9.400 bij elke druk op de knop GEWIST — het vangnet leegde zichzelf.
    //
    // **Gemeten ONDER [map], niet over het hele pad.** Sinds 29-09-2026 wacht een torrent in de
    // keuringsmap (`_keuring`) en wordt hij van daaruit opgeborgen — met deze regel over het hele pad
    // zou élk bestand daarin als "werkmap van de app" overgeslagen worden, en kwam er nooit iets uit.
    // Voor "Opruimen" over de hele downloadmap verandert er niets: daar ligt alles onder [map].
    final onder = '$sep${e.path.substring(dir.path.length)}';
    if (onder.contains('${sep}_inkomend$sep') ||
        onder.contains('$sep$parkeerMap$sep') ||
        onder.contains('$sep$torrentWerkMap$sep') ||
        onder.contains('$sep$keuringMap$sep') ||
        // Een verzameling heeft haar eigen map (verzameling.dart): "Opruimen" zette ze anders terug in Albums\.
        onder.contains('$sep$verzamelMap$sep')) {
      continue;
    }
    // Wat de aanroeper nog niet af vindt — een download die er nog in schrijft. Zie `_inAanmaak` in
    // online.dart: een half bestand opbergen levert een afgekapt nummer in je bibliotheek.
    if (slaOver != null && slaOver(e.path)) continue;
    files.add(e);
  }

  // File everything and let placeFileDetailed decide about duplicates. It compares only against
  // what is already in the SAME album folder, which is the only place a real duplicate can be.
  //
  // This used to dedupe on artist+title across the whole tree, which quietly deleted different
  // RELEASES of one song: the live take on "Live @ Mezzanine" and the studio take on "†" both tag
  // as "Justice | D.A.N.C.E." — only the album differs — so the live version was thrown away.
  for (final f in files) {
    final before = f.path;
    if (keur != null) {
      String? reden;
      try {
        reden = await keur(f);
      } catch (_) {
        reden = null; // de keuring viel om; dat is geen oordeel over het bestand
      }
      if (reden != null) {
        report.afgekeurd++;
        report.tegengehouden.add(before);
        try {
          await _parkeer(f, '$downloadsRoot$sep$parkeerMap$sep$parkeerAfgekeurd');
          report.uitkomst[before] = '$reden — niet in je bibliotheek gezet (staat in $parkeerMap)';
        } catch (_) {
          report.uitkomst[before] = '$reden — niet in je bibliotheek gezet';
        }
        continue;
      }
    }
    // **[alGehad]: dezelfde opname staat er al, onder een andere titel, en deze is niet beter.** Dan
    // vindt [placeFileDetailed] hem nooit — die zoekt op titel en bestandsnaam — en kwam de mindere
    // kopie er gewoon naast te staan. Zie `LibraryStore.bestandenVanLengte` voor het geval.
    if (alGehad != null) {
      var gehad = false;
      try {
        gehad = await alGehad(f);
      } catch (_) {/* niet te zeggen is niet tegenhouden */}
      if (gehad) {
        report.duplicates++;
        try {
          await _parkeer(f, '$downloadsRoot$sep$parkeerMap$sep$parkeerBinnenkomer');
          report.uitkomst[before] =
              'had je al onder een andere titel, even goed of beter — kopie in $parkeerMap';
        } catch (_) {
          // Niet op te bergen én niet opzij te zetten: dan hoort hij ook niet zichtbaar te worden.
          report.tegengehouden.add(before);
          report.uitkomst[before] = 'had je al onder een andere titel, even goed of beter';
        }
        continue;
      }
    }
    // **De looptijd uit het bestand zelf, en [staatAl] alleen als die er is.** [staatAl] is de weg
    // waarlangs een betere kopie ÓP het bestand landt dat er al ligt — precies het vervangen waar dit
    // om draait. Maar zonder looptijd antwoordt die weg op niets meer dan artiest + titel, en dat is
    // het Sting-geval: *Fields of Gold (My Songs Version)* van 2019 werd daar als mindere dubbel van
    // de plaat uit 1993 weggezet. Een Soulseek-download heeft de looptijd uit de catalogus; een
    // torrent heeft alleen zijn eigen kop. Staat die er niet in, dan wordt er gewoon op de eigen
    // albumtag opgeborgen en niets vervangen — liever een kopie te veel dan een opname te weinig.
    final eigen = readTags(f);
    final sec = looptijdInSeconden(f);
    final metDuur = eigen == null || sec == null
        ? eigen
        : TrackTags(
            title: eigen.title,
            artist: eigen.artist,
            album: eigen.album,
            trackNo: eigen.trackNo,
            albumArtist: eigen.albumArtist,
            trackTotal: eigen.trackTotal,
            year: eigen.year,
            seconds: sec,
            vanBestand: eigen.vanBestand,
          );
    // Een andere versie van wat er al ligt (versies.dart): eerst met de looptijd, dan zonder — een vinylrip duurt vaak een
    // paar seconden langer. De vingerafdruk bij [alsVersie] beslist of het dezelfde opname is.
    if (alsVersie != null && staatAl != null && eigen != null && eigen.title.trim().isNotEmpty) {
      final bestaand = (sec == null ? null : staatAl(eigen.artist, eigen.title, seconds: sec)) ??
          staatAl(eigen.artist, eigen.title);
      if (bestaand != null && File(bestaand).existsSync()) {
        String? zin;
        try {
          zin = await alsVersie(f, bestaand);
        } catch (_) {/* dan de gewone weg */}
        if (zin != null) {
          report.moved++;
          report.uitkomst[before] = zin;
          continue;
        }
      }
    }
    // `parkeerAltijd`: alles wat hier langskomt stond al op je schijf, dus elke verliezer — de oude
    // kopie én het binnenkomende — gaat naar `_dubbel` en niet weg. Zie [placeFileDetailed].
    final out = await placeFileDetailed(f, downloadsRoot,
        tags: metDuur, staatAl: sec == null ? null : staatAl, parkeerAltijd: true);
    switch (out.how) {
      case Placement.moved:
        if (out.path != before) report.moved++;
        report.uitkomst[before] = out.verving
            ? 'opgeborgen — verving een mindere kopie (die staat in $parkeerMap)'
            : 'opgeborgen in je bibliotheek';
      case Placement.duplicate:
        report.duplicates++;
        report.uitkomst[before] = 'had je al, even goed of beter — kopie in $parkeerMap';
      case Placement.stuck:
        report.skipped++;
        report.uitkomst[before] = 'niet op te bergen — de tags zijn niet te lezen';
    }
  }
  return report;
}

/// The files Windows and macOS drop into a folder by themselves. A folder holding nothing but
/// these was emptied by us; the user never put them there.
const _osJunk = {'thumbs.db', 'desktop.ini', '.ds_store'};

/// Mag dit bestand mee als de map die het bevat wordt opgeruimd?
///
/// **Het zijbestand van de app hoorde hier ook bij, en dat ontbrak.** Wis je het laatste nummer van
/// een plaat, dan blijft `.debridmusic-album.json` achter; de map telt daardoor als "er staat nog
/// iets echts in" en blijft staan. GEMETEN op 04-09-2026 over Sabers bibliotheek: **93 mappen**
/// bevatten niets anders meer dan dat ene bestand. Zijn eigen woorden waren "heb de indruk soms dat
/// er paar blijven staan" — dit is waar die indruk vandaan komt.
///
/// Het onderscheid dat wél blijft gelden: een hoes die JIJ in die map hebt gezet is geen rommel en
/// houdt de map overeind. Alleen wat het besturingssysteem of de app zélf heeft laten vallen gaat
/// mee — en het zijbestand is per definitie van de app.
bool _magMeeBijOpruimen(FileSystemEntity e) {
  if (e is! File) return false;
  final naam = e.uri.pathSegments.last;
  return _osJunk.contains(naam.toLowerCase()) || naam == kSidecarName;
}

/// True when [child] sits strictly below [root] — never [root] itself.
bool _under(String child, String root) {
  if (root.trim().isEmpty) return false;
  final sep = Platform.pathSeparator;
  String norm(String p) {
    var s = p.replaceAll('/', sep).replaceAll('\\', sep);
    while (s.length > 1 && s.endsWith(sep)) {
      s = s.substring(0, s.length - 1);
    }
    return Platform.isWindows ? s.toLowerCase() : s;
  }

  final c = norm(child), r = norm(root);
  return c.length > r.length + 1 && c.startsWith('$r$sep');
}

/// Remove the folder a file just left, and every parent that empties with it, stopping below
/// [root]. Called from each place that moves a file OUT of a folder.
///
/// Cover art is deliberately not treated as junk. A folder still holding folder.jpg keeps standing,
/// because deleting a picture the user put there is not what "clean up empty folders" means — only
/// the OS's own droppings are swept along.
Future<void> pruneVacated(String vacated, String root) async {
  var dir = Directory(vacated);
  // Eight hops is far more than the tree is deep (root/Albums/Artist/Album/dubbel) and stops a
  // symlink loop from walking the disk.
  for (var hop = 0; hop < 8; hop++) {
    if (!_under(dir.path, root)) return;
    List<FileSystemEntity> kids;
    try {
      if (!await dir.exists()) {
        dir = dir.parent;
        continue;
      }
      kids = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    final onlyJunk = kids.every(_magMeeBijOpruimen);
    if (!onlyJunk) return; // something real is still in there
    try {
      for (final k in kids) {
        await k.delete();
      }
      await dir.delete();
    } catch (_) {
      return; // in use, or no permission — leave it and stop climbing
    }
    dir = dir.parent;
  }
}

/// Sweep every empty folder under [root]. Deepest first, so an artist folder whose only album
/// folder just went goes with it in the same pass.
///
/// Walks the whole tree, so this is a once-per-launch or once-per-tidy job — the everyday case is
/// [pruneVacated], which only looks at the folder a file just left.
Future<void> sweepEmptyFolders(String root) async {
  if (root.trim().isEmpty) return;
  try {
    final dirs = <Directory>[];
    await for (final e in Directory(root).list(recursive: true, followLinks: false)) {
      if (e is Directory) dirs.add(e);
    }
    dirs.sort((a, b) => b.path.length.compareTo(a.path.length)); // deepest first
    for (final d in dirs) {
      if (!_under(d.path, root)) continue; // never the root itself
      try {
        final kids = await d.list(followLinks: false).toList();
        if (!kids.every(_magMeeBijOpruimen)) continue;
        for (final k in kids) {
          await k.delete();
        }
        await d.delete();
      } catch (_) {/* in use — leave this one */}
    }
  } catch (_) {}
}

/// Significant words of a download filename (lowercased, no extension, no bare track numbers) —
/// used to recognise the SAME track offered by different peers, who all name their files
/// differently ("02 Aerodynamic.flac", "Daft Punk - Aerodynamic.flac", "2. Aerodynamic.flac").
/// The number a pressing's stated position means, counted across the whole record.
///
/// A pressing does not always number in integers, and the two exceptions both collide if you just
/// read the first digit:
///   - Vinyl numbers per SIDE — "A3" and "B3" are both "3", and taking that literally puts two
///     tracks on number three and leaves the rest of the record unnumbered.
///   - A double CD numbers per DISC — "1-04" and "2-04" are both "4".
///
/// So a position is resolved by its place in the pressing's own list. That is the one reading that
/// is right for every format, including the plain integer case where it agrees with the number.
int trackNoFromPosition(String position, int disc, List<ChoiceTrack> all) {
  // "1-04": disc-qualified. Take the part after the dash as the within-disc number.
  final dashed = RegExp(r'^(\d+)\s*[-.]\s*(\d+)$').firstMatch(position.trim());
  final plain = dashed == null ? int.tryParse(position.trim()) : int.tryParse(dashed.group(2)!);

  // Single medium and a plain integer: the pressing already says what we want.
  if (plain != null && all.every((t) => t.disc == disc)) return plain;

  // Anything else — a vinyl side, a second disc — is resolved by position in the whole list, which
  // is the number a listener would count to.
  final at = all.indexWhere((t) => t.position == position && t.disc == disc);
  if (at >= 0) return at + 1;
  return plain ?? 0;
}

/// Losse letters met puntjes ertussen, aan elkaar: "Y.M.C.A." wordt "YMCA", "R.E.M." wordt "REM".
///
/// **Waarom (Saber, 24-12-2026, de kerstlijst).** [fileWords] laat woorden van één letter weg, en dan bleef van "Y.M.C.A."
/// niets over: 5000 treffers op Soulseek, en geen enkele telde, ook niet het bestand dat precies zo heette.
String losseLettersAaneen(String s) =>
    s.contains('.') ? s.replaceAllMapped(_losseLetters, (m) => m[0]!.replaceAll('.', '')) : s;
final _losseLetters = RegExp(r'(?<![\p{L}\p{N}])(?:\p{L}\.){2,}(?:\p{L}(?![\p{L}\p{N}]))?', unicode: true);

Set<String> fileWords(String displayName) {
  // Accenten gevouwen, zoals in [normKey] (Saber, 24-10-2026, Céline Dion *D'eux*): "où" viel hier weg als leesteken,
  // "ou" in een bestandsnaam zonder accent bleef staan, en dan was dat een vreemd woord — "J'irai où tu iras" en
  // "Prière païenne" pasten niet op "…ou tu iras.flac" en "Priere paienne.flac". Alleen bij een teken buiten ASCII:
  // dit draait per bestand per zoekopdracht.
  var klein = displayName.toLowerCase();
  if (_buitenAscii(klein)) klein = _fold(klein);
  final noExt = losseLettersAaneen(klein.replaceAll(_bestandsExtensie, ''));
  final words = noExt.split(_nietAlfanumeriek).where((w) => w.length > 1).toSet();
  words.removeWhere(_kaalTracknummer.hasMatch); // drop bare track numbers
  return words;
}

bool _buitenAscii(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) > 127) return true;
  }
  return false;
}

/// Containment similarity of two word sets (0..1) — high when one filename's words are a
/// near-subset of the other's, which tolerates "01 - Everybody" vs "Artist - Everybody".
double wordSim(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final inter = a.intersection(b).length;
  final m = a.length < b.length ? a.length : b.length;
  return inter / m;
}

/// The last segment of a peer's path — the filename as a human would read it.
String baseName(String path) {
  final cut = path.lastIndexOf(_padScheiding);
  return cut < 0 ? path : path.substring(cut + 1);
}

/// Words one name has and the other doesn't, that the other file's FOLDERS don't account for.
///
/// Peers disagree about whether the artist and album belong in the filename, so "Aerodynamic.flac"
/// and "Daft Punk - Discovery - 02 - Aerodynamic.flac" are the same track — but only because
/// "daft", "punk" and "discovery" are right there in the first file's folders. Words that appear
/// nowhere in the other file's path are a different song's title, not a naming habit.
Set<String> _unexplained(Set<String> mine, Set<String> theirs, String theirPath) {
  final context = fileWords(theirPath.replaceAll(_padScheiding, ' '));
  return mine.difference(theirs).where((w) => !context.contains(w)).toSet();
}

/// Are two offered files the same recording, given how differently peers name things?
/// Both arguments are FULL peer paths — the folders are evidence, not noise.
///
/// Two real downloads went wrong here before this was tight enough. "Aerodynamic" scores a perfect
/// 1.0 against "One More Time + Aerodynamic", because the shorter name sits entirely inside the
/// longer one, and a 3:27 click fetched a 6:10 medley of 268 MB. Tightening on running time then
/// let through "Aerodynamic Beats + Forget About the World", which is 3:31 — four seconds from the
/// real track, so no clock can separate them. What separates them is that "beats", "forget" and
/// "world" appear nowhere in the other file's folders, while "daft" and "punk" always do.
bool sameRecording(String pathA, int? durA, String pathB, int? durB) {
  final a = fileWords(baseName(pathA)), b = fileWords(baseName(pathB));
  if (wordSim(a, b) < 0.8) return false;
  // A word that announces a different take — "remix", "live", "edit" — settles it first, however
  // close the running times, and they can be close: the Slum Village remix of Aerodynamic is 3:35
  // against the original's 3:27.
  if (a.difference(b).union(b.difference(a)).any(_versionWordRe.hasMatch)) return false;
  if (_unexplained(b, a, pathA).isNotEmpty) return false;
  if (_unexplained(a, b, pathB).isNotEmpty) return false;
  final da = durA ?? 0, db = durB ?? 0;
  if (da > 0 && db > 0) return (da - db).abs() <= 12;
  return true;
}

/// Bieden twee peers hetzelfde BESTAND aan — niet dezelfde opname, hetzelfde bestand?
///
/// Nadrukkelijk strenger dan [sameRecording], en met een andere opdracht. Die functie is bewust ruim:
/// hij zoekt kopieën van hetzelfde nummer, want voor een automatische download geldt hoe meer peers
/// hoe beter. Deze is er juist voor het geval dat de gebruiker ZELF een regel heeft aangeklikt. Dan is
/// "een andere rip van hetzelfde nummer" geen bruikbaar alternatief maar precies de overrule die hij
/// wilde wegnemen — bij Joe Dassin leverde de ruime regel een ánder nummer op.
///
/// Vier eisen, en elk van de vier is een keer nodig geweest:
/// * dezelfde basisnaam MET extensie — mapnamen verschillen per peer, de bestandsnaam niet;
/// * dezelfde extensie — een mp3 en een flac met dezelfde naam zijn niet hetzelfde bestand;
/// * grootte binnen 2% of 1 MB, wat het ruimst is — tags en een ingesloten hoes schelen makkelijk een
///   halve megabyte, dus byte-gelijkheid eisen zou elke echte kopie afwijzen;
/// * speelduur binnen 2 seconden als beide hem melden. Niet de twaalf van [sameRecording]: die marge
///   bestaat juist om verschillende rips te overbruggen, en dat is hier het tegenovergestelde.
///
/// Meldt een peer niets (grootte 0, duur onbekend), dan blijft alleen naam en extensie over. Liever
/// een korte terugvallijst dan een verkeerd bestand: als er niets overblijft hoort de app dat te
/// zeggen, niet iets anders te halen.
bool zelfdeBestand(String pathA, int sizeA, int? durA, String pathB, int sizeB, int? durB) {
  final a = baseName(pathA).trim().toLowerCase();
  final b = baseName(pathB).trim().toLowerCase();
  if (a.isEmpty || b.isEmpty) return false;
  if (normKey(a) != normKey(b)) return false;
  if (_ext(a) != _ext(b)) return false;
  if (sizeA > 0 && sizeB > 0) {
    final tweeProcent = (sizeA * 0.02).round();
    final speling = tweeProcent > 1024 * 1024 ? tweeProcent : 1024 * 1024;
    if ((sizeA - sizeB).abs() > speling) return false;
  }
  final da = durA ?? 0, db = durB ?? 0;
  if (da > 0 && db > 0 && (da - db).abs() > 2) return false;
  return true;
}

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i <= 0 || i == name.length - 1 ? '' : name.substring(i + 1);
}

/// Binnen hoeveel seconden van de officiële lengte een kopie "de" lengte heeft.
///
/// Twee rips van dezelfde persing verschillen een tel of twee (een andere gapless-snit, wat stilte
/// aan het eind); een live-opname, een radio-edit of een andere mix zit daar bijna altijd buiten.
/// Gemeten op 30-09-2026 met Sam Smith — I'm Not The Only One, officieel 3:59: de studiokopieën bij
/// de peers stonden op 3:59, de live-opname uit de Royal Albert Hall op 3:54.
const kLengteExact = 2;

/// Heeft deze kopie de officiële lengte? Onbekend aan een van beide kanten is NEE — dat is geen
/// weigering (zie [fileOffersTitle] voor de ruime grens), alleen geen voorrang.
bool lengteKlopt(int? officieel, int? gevonden) =>
    officieel != null &&
    gevonden != null &&
    officieel > 0 &&
    gevonden > 0 &&
    (officieel - gevonden).abs() <= kLengteExact;

/// Versiewoorden die in een MAPNAAM iets zeggen over wat erin staat.
///
/// Smaller dan [_versionWordRe], en met opzet: "radio", "edit", "mix" en "version" staan in de naam
/// van talloze gewone verzamelmappen ("Radio 538 Hitzone", "Club Mix 2005"). Deze woorden zeggen in een
/// map maar één ding. Met meervouden, want mappen heten "Remixes" en "Sessions".
final _mapVersieRe = RegExp(
    r'\b(live|concert|unplugged|acoustic|remix(?:es|ed)?|demos?|karaoke|instrumentals?|sessions?|bootleg)\b');

/// Zegt de map van [path] dat dit een ándere uitvoering is dan [title] van [album]?
///
/// **Waarom de map, en niet alleen de naam.** [fileOffersTitle] weigerde "(Live …)" al in de
/// bestandsnaam, maar een live-plaat heet bij veel peers gewoon "04 - I'm Not The Only One.flac" —
/// het merk staat één laag hoger, in "Gloria (Live From The Royal Albert Hall)". Dat kwam erdoor.
///
/// Alleen de laatste drie mappen (plaat, schijf, artiest), en een woord dat ook in de titel, het
/// album of de artiest staat telt niet: wie *MTV Unplugged* aanvult, hoort unplugged-kopieën te
/// krijgen, en de band Live heet nu eenmaal zo.
bool mapVerraadtAndereVersie(String title, String album, String artist, String path) {
  final delen = path.split(_padScheiding).where((d) => d.isNotEmpty).toList();
  if (delen.length < 2) return false;
  final begin = delen.length - 4 < 0 ? 0 : delen.length - 4;
  final mappen = delen.sublist(begin, delen.length - 1).join(' ').toLowerCase();
  final bekend = '$title $album $artist'.toLowerCase();
  for (final m in _mapVersieRe.allMatches(mappen)) {
    final woord = m.group(1)!;
    // De stam, zodat "Remixes" in de map wordt verklaard door "(Remix)" in de titel.
    final stam = woord.startsWith('remix')
        ? 'remix'
        : woord.startsWith('demo')
            ? 'demo'
            : woord.startsWith('instrumental')
                ? 'instrumental'
                : woord.startsWith('session')
                    ? 'session'
                    : woord;
    if (!RegExp('\\b$stam').hasMatch(bekend)) return true;
  }
  return false;
}

/// Does [path] offer the track called [title] by [artist]?
///
/// Unlike [sameRecording] this compares a bare catalogue title against a peer's path, so there is
/// no second filename to explain the extra words — the artist's own name does that job instead.
///
/// [album]: als hij bekend is, weigert ook een map die een andere uitvoering verraadt — zie
/// [mapVerraadtAndereVersie]. Zonder album blijft die toets uit: dan valt "hoort bij wat je vraagt"
/// niet te onderscheiden van "een andere versie".
bool fileOffersTitle(String title, int? titleDur, String artist, String path, int? fileDur,
    {String? album}) {
  // **Een nepmerk weegt niet mee**, aan geen van beide kanten. "(Album Version)", "(Album Mix)" en
  // "(Main Version)" zijn de gewone plaatopname (zie `_geenEchtMerk`), maar hier telden ze als twee
  // woorden die in de bestandsnaam ontbraken, plus het versiewoord "version". Gemeld op 15-10-2026:
  // op een album van Marc Lavoine kregen precies de nummers met "(Album Version)" in de titel nul
  // bronnen, die zonder 21 tot 41 — "Passent Les Nuages (Album Version)" tegen "02 - Passent les
  // nuages.flac" zei nee. Omgekeerd net zo. Een echt merk blijft staan ([withoutFakeVersion]).
  final eigenlijk = withoutFakeVersion(title);
  // **Een ander deel is een ander nummer.** "Love in This Club, Part 2" en "Love in This Club" deelden
  // hier het bestand "Love in This Club (feat. Young Jeezy).flac" (gemeten op de eigen bibliotheek,
  // 15-10-2026): het deelnummer werd nergens vergeleken. Nu apart, Romeins of Arabisch als hetzelfde
  // getal ("Part II" = "Pt. 2"); daarna doet het in de woorden niet meer mee ([_teVergelijken]).
  if (_partNumber(eigenlijk) != _partNumber(baseName(path))) return false;
  if (album != null && mapVerraadtAndereVersie(eigenlijk, album, artist, path)) return false;
  // Wat de titel over de VERSIE zegt, kan in de map staan in plaats van in de bestandsnaam. Zie
  // [versieVolgtUitMap]: op *My Songs* heet nummer 7 bij elke peer gewoon "07 Fields of Gold.flac",
  // en het merk "(My Songs Version)" staat één laag hoger. Zonder deze uitzondering werd juist de
  // goede kopie geweigerd en bleef alleen de gewone versie over.
  //
  // **Staat het merk OOK in de bestandsnaam, dan telt de volle titel.** Gemeten op 15-10-2026: in de map
  // "MORNING DEW (DONK) REMIX PACK" werd "02 - MORNING DEW (DONK MIX).flac" geweigerd voor precies die
  // titel — het merk ging eraf omdat de map het droeg, en toen was "mix" in de naam een vreemd
  // versiewoord. Daarom beide proberen: met en zonder het merk.
  final uitMap = versieVolgtUitMap(eigenlijk, path);
  // Een gast in de bestandsnaam van de peer weegt niet mee — maar alleen bij een titel met een ECHTE
  // versie ("Scream Louder (Flyte Tyme Remix) (feat. Janet Jackson).flac" voor "Scream Louder (Flyte
  // Tyme remix)"): daar beslist de mixnaam welke opname het is. Bij een kale titel blijft de gast
  // tellen, want daar kan hij het verschil zíjn: Adele's *30* heeft "Easy On Me" én het duet met Chris
  // Stapleton. En een gast in de officiële titel telt altijd mee; `matchAlbumTracks` heeft daar een
  // eigen rem voor (gastartiest_test).
  final gastWeg = !_gastRe.hasMatch(eigenlijk) && versionMarkers(eigenlijk).isNotEmpty;
  final naam = withoutFakeVersion(baseName(path));
  final plek = _plaatkantVooraan.firstMatch(naam)?.group(1)?.toLowerCase();
  final fw = fileWords(_teVergelijken(gastWeg ? naam.replaceAll(_gastRe, ' ') : naam));
  // Leeg kan: "03 - 5, 6, 7, 8.flac" en "06 - 22.flac" houden na het volgnummer niets over. Een titel met woorden past
  // dan nooit (de overlap in `klopt` is nul); een titel van losse tekens wel ([_losseTekensPassen]).
  // Anything the filename says beyond the title must be the artist, the album, or the folders it
  // sits in — otherwise it is another song sharing a word with this one.
  final known = fileWords(_teVergelijken('$artist ${path.replaceAll(_padScheiding, ' ')}'.replaceAll(baseName(path), '')));
  // **De naam van de artiest is geen versiewoord.** De band Live heet zo, en elke peer die de artiest
  // in de bestandsnaam zet — "Live - V - 13 - Overcome.flac", "13-live-overcome.flac" — droeg daardoor
  // het woord "live", en dat telde als een live-opname. Gemeld op 15-10-2026: "Overcome" kreeg één
  // bron. Alleen buiten haakjes: "Overcome (Live).flac" blijft een live-opname, ook van deze band.
  // [mapVerraadtAndereVersie] laat de artiest om dezelfde reden al buiten beschouwing voor de mappen.
  final vanArtiest = fileWords(_teVergelijken(artist))
    ..removeAll(fileWords(_teVergelijken([for (final m in _haakjesDeelRe.allMatches(naam)) m[0]!].join(' '))));
  bool klopt(String vergelijkbaar) {
    final tw = fileWords(_teVergelijken(vergelijkbaar));
    if (tw.isEmpty) {
      if (!_losseTekensPassen(vergelijkbaar, naam)) return false;
      // Verder niets dat de titel niet noemt: geen versiewoord, en geen woord buiten artiest, plaat en mappen. De plaat
      // telt hier ook als hij alleen in de bestandsnaam staat ("Step One (1998) - 03 - 5, 6, 7, 8.flac"): naast losse
      // tekens is er geen titelwoord dat hem zou kunnen dekken.
      final ookPlaat = {...known, ...fileWords(_teVergelijken(album ?? ''))};
      return !fw.any((w) =>
          (_versionWordRe.hasMatch(w) && !vanArtiest.contains(w)) ||
          (!ookPlaat.contains(w) && !_alleenCijfers.hasMatch(w) && w != plek));
    }
    if (tw.intersection(fw).length / tw.length < 0.75) return false;
    if (tw.difference(fw).any(_versionWordRe.hasMatch) ||
        fw.difference(tw).any((w) => _versionWordRe.hasMatch(w) && !vanArtiest.contains(w))) {
      return false;
    }
    // Een los getal dat de titel niet noemt, is een volgnummer ("3586. Alana Dante - …"), geen woord. Net zo de kant
    // van een plaat vooraan ("A1 - One More Time.flac", "D3 - Too Long.flac"): zo heten de nummers in een vinylrip.
    // Gemeten op 25-10-2026 bij Daft Punk, Discovery: de torrent "[24/96] … FLAC (tracks)" bij TorBox had alle veertien
    // nummers zo, en "Zoek hi-res" vond er geen enkel in.
    return !fw.difference(tw).any((w) => !known.contains(w) && !_alleenCijfers.hasMatch(w) && w != plek);
  }

  if (!klopt(eigenlijk) && !(uitMap && klopt(withoutVersionText(eigenlijk)))) return false;
  final a = titleDur ?? 0, b = fileDur ?? 0;
  if (a > 0 && b > 0) return (a - b).abs() <= 12;
  return true;
}

final _alleenCijfers = RegExp(r'^\d+$');

/// Een titel van losse tekens in een bestandsnaam. [fileWords] laat woorden van één teken en kale getallen vallen
/// (volgnummers), en dan hield zo'n titel niets over: geen enkel bestand paste. Saber, 26-10-2026, Steps — *Step One*:
/// "5, 6, 7, 8" kreeg nul bronnen, terwijl één zoekopdracht op de plaat 36 verliesvrije kopieën gaf ("03 - 5, 6, 7,
/// 8.flac", "Steps - Step One - 03 - 5, 6, 7, 8.flac", "5, 6, 7, 8 - Steps.flac"). Hier beslist de volgorde: dezelfde
/// tekens aaneengesloten, of samen als één woord ("5678.flac"). Wat er verder in de naam staat, kijkt [fileOffersTitle].
bool _losseTekensPassen(String titel, String naam) {
  List<String> tekens(String s) {
    var klein = s.toLowerCase();
    if (_buitenAscii(klein)) klein = _fold(klein);
    return klein.split(_nietAlfanumeriek).where((w) => w.isNotEmpty).toList();
  }

  final tt = tekens(titel);
  if (tt.isEmpty) return false;
  final ft = tekens(naam.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,4}$'), ''));
  if (ft.contains(tt.join())) return true;
  for (var i = 0; i + tt.length <= ft.length; i++) {
    var gelijk = true;
    for (var j = 0; j < tt.length && gelijk; j++) {
      gelijk = ft[i + j] == tt[j];
    }
    if (gelijk) return true;
  }
  return false;
}

/// De kant en de plaats op een plaat vooraan in een bestandsnaam: "A1 - ", "b2. ", "D3_".
final _plaatkantVooraan = RegExp(r'^\s*([a-hA-H]\d{1,2})(?=[\s._\-])');
final _haakjesDeelRe = RegExp(r'[(\[{][^)\]}]*[)\]}]');

/// De titel zonder "(feat. Diam's)", of null als er geen gast in staat. Zie `zeefKandidatenNu`.
String? titelZonderGast(String titel) {
  final z = titel.replaceAll(_gastRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return z.isEmpty || z == titel.trim() ? null : z;
}

/// De woorden van de gast in een titel: "À 20 ans (feat. Diam's)" → {diam}.
Set<String> gastWoorden(String titel) {
  final uit = <String>{};
  for (final m in _gastRe.allMatches(titel)) {
    uit.addAll(fileWords(m[0]!));
  }
  return uit..removeAll(const {'feat', 'featuring', 'ft', 'with'});
}
/// Een gast: "(feat. …)", "ft. …", en sinds 24-10-2026 ook "(with …)" vooraan in de haakjes — Deezer schrijft
/// "J'irai où tu iras (with Jean-Jacques Goldman)", en de zeef eiste die namen dan in elke bestandsnaam (Saber: 14
/// bronnen, waar de andere nummers van de plaat er 230 hadden). Zoals in de radio (uitvoeringVan in radiokeuze.dart)
/// geen gast als er een orkest, strijkers of koor staat, of een versiewoord: "(with Strings)" en "(with X Remix)" zijn
/// een andere uitvoering. Een "with" midden in een titel ("Dance With Me") telt nooit.
final _gastRe = RegExp(
    r'[(\[]\s*(?:feat\.?|featuring|ft\.?)\s[^)\]]*[)\]]'
    r'|[(\[]\s*with\s(?![^)\]]*\b(?:orchestra|orchestral|philharmonic|symphonic|strings|choir|remix|rmx|mix|edit|version|dub|live)\b)[^)\]]*[)\]]'
    r'|\b(?:feat\.|featuring|ft\.)\s[^(\[]*?(?=\s[-–]\s|[(\[]|$)',
    caseSensitive: false);
final _afkortingRe = RegExp(r'\b(?:[A-Za-z]\.){2,}');
final _schijfRe = RegExp(r'\b(?:cd|disc|disk)\s*[-_]?\s*\d{1,2}\b', caseSensitive: false);

/// Een naam zoals hij vergeleken wordt: zonder schijfaanduiding, deelnummer en puntjes in afkortingen.
/// (De gastartiest gaat er alleen aan de kant van de bestandsnaam af, in [fileOffersTitle].)
///
/// Gemeten op 15-10-2026 over de eigen bibliotheek (117 nummers waarvan de gevraagde versie in de map
/// stond): "Scream Louder (Flyte Tyme Remix) (feat. Janet Jackson).flac" werd geweigerd voor "Scream
/// Louder (Flyte Tyme remix)" omdat "janet jackson" niet in de titel stond, "Oceans (UHT Radio Mix)"
/// voor "Oceans (U.H.T. Radio Mix)" omdat de puntjes "uht" in losse letters braken, en "Stromae -
/// CD-01 - Te quiero (…)" omdat "cd" nergens in de titel stond. Een gastartiest of een schijfnummer
/// zegt niets over de VERSIE; de versiewoorden en de lengte beslissen dat nog steeds.
String _teVergelijken(String s) => s
    .replaceAllMapped(_afkortingRe, (m) => m[0]!.replaceAll('.', ''))
    .replaceAll(_schijfRe, ' ')
    .replaceAll(_partRe, ' ');

/// A Soulseek search query for one track — broad enough to be found, so the precise matching can
/// be left to [fileOffersTitle] afterwards.
///
/// Soulseek matches folded tokens and does badly with apostrophes and bracketed asides: a query
/// for `Get Down (You're the One for Me)` returns far fewer peers than `get down` does, and can
/// return none while live copies plainly exist — a peer that names the file `You're` tokenises to
/// `you re`, which the term `youre` never matches. So the brackets and punctuation come off here,
/// the strong words stay, and the full title still decides which results are really this song.
String soulseekQuery(String artist, String title, {String? album}) {
  // Letters met een accent horen bij het woord. Hier stond `[^a-z0-9]`, en dan werd "Débranche!" van France Gall de
  // zoekterm "branche" en "Beyoncé" "beyonc". Gemeten op 26-10-2026: "france gall branche" gaf 1 bestand, "france gall
  // debranche" 550 en "france gall débranche" 789 — met accent vindt Soulseek het meest.
  List<String> tok(String s) =>
      s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.length > 1).toList();
  // Drop "(You're the One for Me)"-style asides; they hurt the search and are recovered by the
  // title filter. If a title is ALL aside — "(Everything I Do)" — keep it rather than search blank.
  final body = tok(title.replaceAll(RegExp(r'[(\[{][^)\]}]*[)\]}]'), ' '));
  // Een titel van alleen losse tekens ("5, 6, 7, 8"): Soulseek negeert woorden van één teken, dus zocht dit op de
  // artiest alleen. De plaat vindt de mappen waar het nummer in staat ([titelZonderZoekwoord]).
  final titel = body.isEmpty ? tok(title) : body;
  if (titel.isEmpty && album != null) return [...tok(artist), ...tok(album)].join(' ');
  return [...tok(artist), ...titel].join(' ');
}

/// Heeft [titel] geen woord van twee tekens of meer? Zo'n titel ("5, 6, 7, 8" van Steps, "3" van Britney Spears) vindt
/// Soulseek niet: die negeert woorden van één teken ([soulseekQuery], [fileOffersTitle]).
bool titelZonderZoekwoord(String titel) {
  var klein = titel.toLowerCase();
  if (_buitenAscii(klein)) klein = _fold(klein);
  return !RegExp(r'[a-z0-9]{2,}').hasMatch(klein);
}

/// A name with Discogs' bookkeeping stripped off.
///
/// Discogs has to keep artists apart who share a name, so it appends a number — "Adele (3)" — and
/// marks a name variation with a trailing asterisk — "Kim 'Kay*". Neither is part of anyone's name.
/// Taking a Discogs credit at face value put eighteen of those into the library, and "Adele (3)"
/// ended up on the now-playing bar.
String cleanArtistName(String name) {
  var s = name.trim();
  s = s.replaceAll(RegExp(r'\s*\(\d{1,3}\)$'), '');
  s = s.replaceAll(RegExp(r'\*+$'), '');
  final out = s.trim();
  return out.isEmpty ? name.trim() : out;
}
