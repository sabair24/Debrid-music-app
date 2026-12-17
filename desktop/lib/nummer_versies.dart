/// Welke versies van één nummer bestaan er, en welke bedoel je?
///
/// Saber, 16-12-2026, bij "download voor mij alane van wes": *"hij moet duidelijk verstaan welke mixen en zo ook"*.
/// Zijn keuze: noem je geen mix, dan de gewone versie, met de andere eronder; noem je er een die nergens bestaat, dan
/// de andere versies om uit te kiezen.
///
/// **Gemeten op 16-12-2026, "Alane" van Wes.** Een taalmodel kan dit niet uit het hoofd, en één catalogus ook niet:
///
/// * Er zijn zo'n twintig versies. De gewone duurt 219 s en "Todd Terry's Radio Mix" 220 s: de lengte scheidt ze niet.
/// * Deezer heeft er zeven die gewoon "Alane" heten (plaat "Alane Remixes", 249 tot 642 s). iTunes noemt diezelfde
///   zeven bij naam ("Trouser Enthusiasts Orgasmic Apparition Mix", 642 s) — maar mist de gewone versie.
///
/// Daarom beide naast elkaar ([voegVersiesSamen]): een naamloze Deezer-regel met de lengte van een iTunes-regel met
/// naam is die regel. Wat dan overblijft, kiest [kiesVersie] op de woorden die je noemde. Geen van beide gokt: past er
/// niets of passen er meer, dan is dat het antwoord.
library;

import 'catalog.dart' show CatalogTrackHit;
import 'radiokeuze.dart' show artiestDelen, basisTitel, nooitOpRadio, vouw, zelfdeArtiest;
import 'recommend.dart' show RecTrack;
import 'versie_woorden.dart';

/// Eén versie van een nummer.
class NummerVersie {
  const NummerVersie({
    required this.artiest,
    required this.titel,
    this.merk = '',
    this.met = '',
    this.seconden = 0,
    this.rang = 0,
    this.album,
    this.hoes,
    this.fragment,
    this.naamloos = false,
  });

  final String artiest;

  /// De volledige titel uit de catalogus ("Alane (Todd Terry's Radio Mix)"): daarmee wordt gezocht en opgeborgen.
  final String titel;

  /// Alleen de versie ("Todd Terry's Radio Mix"), of leeg bij de gewone.
  final String merk;

  /// Wie er meedoet en op de gewone versie niet ("Chris Stapleton", "Robin Schulz"), of leeg.
  final String met;
  final int seconden;

  /// Hoe bekend (Deezer); 0 als alleen iTunes hem heeft.
  final int rang;
  final String? album;
  final String? hoes;

  /// 30 seconden om te horen of dit hem is.
  final String? fragment;

  /// De catalogus noemt geen versie, maar de lengte is duidelijk anders dan die van de gewone.
  final bool naamloos;

  bool get gewoon => merk.isEmpty && met.isEmpty && !naamloos;

  /// Hoe hij in de lijst heet.
  String get etiket {
    final delen = [if (merk.isNotEmpty) merk, if (met.isNotEmpty) 'met $met'];
    if (delen.isNotEmpty) return delen.join(' · ');
    return naamloos ? 'Versie zonder naam' : 'Gewone versie';
  }

  CatalogTrackHit get treffer =>
      CatalogTrackHit(titel, artiest, hoes, album: album, seconden: seconden > 0 ? seconden : null, preview: fragment);
}

/// Alles wat er van dit nummer gevonden is: de gewone vooraan, dan de bekendste, live en naamloos achteraan.
class NummerVersies {
  const NummerVersies(this.alle, {this.familie = const []});
  final List<NummerVersie> alle;

  /// Versies die onder een iets andere titel staan ("Insomnia 2.0 (Avicii Remix)" bij "Insomnia"). Alleen voor wie een
  /// mix noemt die bij [alle] niet staat.
  final List<NummerVersie> familie;

  NummerVersie? get gewone => alle.isNotEmpty && alle.first.gewoon ? alle.first : null;
}

/// Wat [kiesVersie] ervan vindt.
enum VersieOordeel {
  /// Precies één versie past: die.
  zeker,

  /// Er passen er meer: kies zelf uit [VersieKeuze.mogelijk].
  meer,

  /// Wat je noemde staat er niet tussen: kies uit alle versies.
  onbekend,
}

class VersieKeuze {
  const VersieKeuze(this.oordeel, {this.keuze, this.mogelijk = const []});
  final VersieOordeel oordeel;
  final NummerVersie? keuze;
  final List<NummerVersie> mogelijk;
}

/// Zoveel seconden mogen twee regels met dezelfde naam verschillen en toch dezelfde versie zijn: "Monster Mix" van
/// Insomnia staat er met 8:35, 8:38 en 8:42. Dezelfde marge als de zeef op Soulseek (`binnenLengteMarge`).
const int kZelfdeVersieSeconden = 12;

/// Zo dicht moet een naamloze regel bij een regel mét naam liggen om dezelfde te zijn.
const int kNaamloosSeconden = 4;

typedef _Regel = ({String artiest, String titel, int seconden, int rang, String? album, String? hoes, String? fragment});

/// [basisTitel], maar de haakjes eerst: "Alane (Trouser Enthusiasts - Radio Edit)" is gewoon "Alane".
String _basis(String titel) {
  final kaal = titel.replaceAll(RegExp(r'[\(\[].*$'), '').trim();
  return basisTitel(kaal.isEmpty ? titel : kaal);
}

/// Een verzamelplaat, op de naam af. De bekendste regel staat bij Deezer vaak op zo'n plaat ("2gether 90 (Années 90)"
/// voor Children); dan hoort het nummer thuis op de single of het album van de artiest zelf, als die er ook is.
final _verzamelnaam = RegExp(
    r"\b(hits?|best|greatest|ultimate|essentials?|annees|collection|vol(?:ume)?|party|top\s?\d+|\d{2}(?:'?s|er)|classics?|"
    r'various|anthems|pure|dance|workout|playlist|soundtrack|now|remember|masters|retro|club)\b|\d{4}',
    caseSensitive: false);

/// De andere namen in een artiestregel ("Robin Schulz & Wes" bij Wes: Robin Schulz).
final _tussenNamen = RegExp(r'\s*[&,+]\s*|\s+(?:x|vs\.?|versus|feat\.?|ft\.?|featuring|with)\s+', caseSensitive: false);

List<String> _anderen(String regel, String artiest) {
  final wil = artiestDelen(artiest);
  return [
    for (final d in regel.split(_tussenNamen))
      if (d.trim().isNotEmpty && artiestDelen(d).intersection(wil).isEmpty) d.trim()
  ];
}

/// Leg Deezer en iTunes naast elkaar voor [titel] van [artiest].
///
/// [deezer] en [itunes]: de ruwe zoekresultaten, met alles erin. Covers, karaoke en andere artiesten vallen hier af.
NummerVersies voegVersiesSamen(
  List<({CatalogTrackHit hit, int rang})> deezer,
  List<RecTrack> itunes, {
  required String artiest,
  required String titel,
}) {
  final basis = _basis(titel);
  if (basis.isEmpty) return const NummerVersies([]);
  final regels = _regels(deezer, itunes).where((r) => zelfdeArtiest(r.artiest, artiest)).toList();
  final vanHem = artiestDelen(artiest);

  // Wat een titel over de versie zegt, en wie er meedoet. Een remixer die ook als artiest vermeld staat ("Everything
  // But The Girl & Todd Terry — Missing (Todd Terry Club Mix)") is geen gast.
  ({String merk, String met, String rest, bool samen}) lees(_Regel r) {
    final v = versieUitTitel(r.titel);
    final erbij = _anderen(r.artiest, artiest);
    final inMerk = sterkeWoorden(v.merk);
    final namen = <String>[];
    for (final n in [...erbij, ..._anderen(v.gast, artiest)]) {
      final w = sterkeWoorden(n);
      if (w.isNotEmpty && w.every((x) => bevatWoord(inMerk, x))) continue;
      if (namen.any((al) => sterkeWoorden(al).containsAll(w))) continue;
      namen.add(n);
    }
    return (merk: v.merk, met: namen.join(', '), rest: v.rest, samen: erbij.isNotEmpty);
  }

  List<_Groep> bouw(Iterable<_Regel> bij) {
    final uit = <_Groep>[];
    for (final r in bij) {
      final l = lees(r);
      // Een stuk uit een dj-set: te kort en in elkaar gemixt.
      if (djMix.hasMatch(r.titel)) continue;
      final sleutel = '${merkSleutel(l.merk)}|${merkSleutel(l.met)}|${merkSleutel(l.rest)}';
      final al = uit.where((g) =>
          g.sleutel == sleutel &&
          (g.r.seconden == 0 || r.seconden == 0 || (g.r.seconden - r.seconden).abs() <= kZelfdeVersieSeconden));
      if (al.isEmpty) {
        uit.add(_Groep(sleutel, r, merk: l.merk, met: l.met, rest: l.rest, samen: l.samen));
        continue;
      }
      final g = al.first;
      // Dezelfde opname op een eigen plaat in plaats van een verzamelaar.
      if (_verzamelnaam.hasMatch(vouw(g.r.album ?? '')) &&
          (r.album ?? '').isNotEmpty &&
          !_verzamelnaam.hasMatch(vouw(r.album!)) &&
          (g.r.seconden - r.seconden).abs() <= 3) {
        g.r = r;
      }
      g.fragment ??= r.fragment;
    }
    return uit;
  }

  final alle = bouw(regels.where((r) => _basis(r.titel) == basis));
  final familie = bouw(regels.where((r) {
    final b = _basis(r.titel);
    return b != basis && b.startsWith(basis) && b.length <= basis.length + 4;
  }));

  // Wat er tussen haakjes staat en bij de titel hoort: je zei het zelf, of de meeste regels hebben het ("Da Ba Dee").
  // De rest is een versie die zich niet zo noemt: "Blue (Da Ba Dee) [Glamour Jump Cut]".
  List<String> deel(_Groep g) => [for (final d in g.rest.split(' · ')) if (d.isNotEmpty) d];
  final ondertitel = {for (final d in versieUitTitel(titel).rest.split(' · ')) merkSleutel(d)};
  for (final d in {for (final g in alle) ...deel(g).map(merkSleutel)}) {
    if (alle.where((g) => deel(g).map(merkSleutel).contains(d)).length * 2 >= alle.length) ondertitel.add(d);
  }
  String extra(_Groep g) => [for (final d in deel(g)) if (!ondertitel.contains(merkSleutel(d))) d].join(' · ');

  // De gewone: zonder versie in de titel, van deze artiest zelf, de bekendste. Heeft elke regel een gast ("Telephone
  // (feat. Beyoncé)"), dan hoort die bij het nummer en is dat de gewone.
  final genoemd = [for (final g in alle) if (g.merk.isNotEmpty) g];
  final top = alle.fold(0, (m, g) => g.rang > m ? g.rang : m);
  _Groep? gewone;
  for (final eigen in [true, false]) {
    for (final g in alle) {
      if (g.merk.isNotEmpty || (eigen && (g.samen || !vanHem.containsAll(artiestDelen(g.r.artiest))))) continue;
      if (extra(g).isNotEmpty && g.rang < top) continue;
      if (gewone == null || g.rang > gewone.rang) gewone = g;
    }
    if (gewone != null) break;
  }
  // Alleen iTunes heeft hem, op een verzamelaar, en hij duurt even lang als de bekende "Video Edit": dan is het die.
  final g1 = gewone;
  final eigenlijk = g1 == null || g1.rang > 0
      ? null
      : genoemd.where((g) =>
          g.rang > 0 && isGewoonGenoemd(g.merk, g.met) && (g.r.seconden - g1.r.seconden).abs() <= kNaamloosSeconden);
  final g0 = eigenlijk == null || eigenlijk.isEmpty ? g1 : null;
  final uit = <NummerVersie>[if (g0 != null) g0.versie(merk: '', met: '')];
  for (final g in alle) {
    if (identical(g, g0)) continue;
    if (g.merk.isNotEmpty) {
      uit.add(g.versie());
      continue;
    }
    final verschil = g0 == null ? 999 : (g.r.seconden - g0.r.seconden).abs();
    // Hetzelfde nummer, met of zonder ondertitel of gast vermeld: geen eigen versie. Een gast die er bij de gewone niet
    // is, blijft een eigen versie ("Easy On Me" met Chris Stapleton duurt even lang).
    if (g0 != null && verschil <= kNaamloosSeconden && (g.met.isEmpty || g.met == g0.met)) continue;
    if (g.met.isNotEmpty && g.met != g0?.met) {
      uit.add(g.versie(merk: extra(g)));
      continue;
    }
    if (extra(g).isNotEmpty) {
      uit.add(g.versie(merk: extra(g)));
      continue;
    }
    // Naamloos, met de lengte van een versie die wél een naam heeft: die staat er al.
    if (verschil <= kZelfdeVersieSeconden ||
        genoemd.any((x) => (x.r.seconden - g.r.seconden).abs() <= kNaamloosSeconden)) {
      continue;
    }
    // "Sandstorm (uk mix)" duurt 6:41 en de gewone 3:45: dan zegt "uk mix" wel degelijk iets.
    final naam = _naamTussenHaakjes.firstMatch(g.r.titel)?.group(1)?.trim() ?? '';
    uit.add(naam.isEmpty ? g.versie(met: '', naamloos: true) : g.versie(merk: naam, met: ''));
  }
  int groep(NummerVersie v) => v.gewoon ? 0 : (v.naamloos ? 3 : (sterkeWoorden(v.merk).contains('live') ? 2 : 1));
  final volgorde = {for (var i = 0; i < uit.length; i++) uit[i]: i};
  uit.sort((a, b) {
    final ga = groep(a), gb = groep(b);
    if (ga != gb) return ga.compareTo(gb);
    return a.rang != b.rang ? b.rang.compareTo(a.rang) : volgorde[a]!.compareTo(volgorde[b]!);
  });
  return NummerVersies(uit, familie: [for (final g in familie) g.versie(merk: _familieMerk(g, basis))]);
}

final _naamTussenHaakjes = RegExp(r'[\(\[]([^\)\]]*\b(?:mix|version|versie)\b[^\)\]]*)', caseSensitive: false);

/// Woorden waarmee de bekende uitvoering zelf heet als de catalogi geen regel zonder naam hebben: van "Blue (Da Ba
/// Dee)" bestaat er alleen een "Video Edit", een "Ice Pop Radio" en remixen.
const _gewoneNamen = {'radio', 'video', 'short', 'original', 'main', 'album', 'vocal'};

/// Is dit de gewone, maar met een naam? Wie er een naam van een remixer of gast bij heeft, is dat niet.
bool isGewoonGenoemd(String merk, String met) {
  final w = sterkeWoorden(merk);
  return met.isEmpty && w.isNotEmpty && w.every(_gewoneNamen.contains);
}

/// Van wie is [titel]? De artiesten die een nummer met precies deze titel hebben, de bekendste eerst — voor een zin
/// zonder artiest ("download Alane"), of met een die het niet heeft ("Show Me Love van Robin Miles": Robin S).
List<({String artiest, int rang})> wieZingt(
    List<({CatalogTrackHit hit, int rang})> deezer, List<RecTrack> itunes, String titel) {
  final basis = _basis(titel);
  final per = <String, ({String artiest, int rang})>{};
  for (final r in _regels(deezer, itunes)) {
    if (_basis(r.titel) != basis) continue;
    final k = (artiestDelen(r.artiest).toList()..sort()).join('|');
    if (k.isEmpty || per.containsKey(k)) continue;
    per[k] = (artiest: r.artiest, rang: r.rang);
  }
  return per.values.toList();
}

/// Alles uit beide catalogi, de bekendste eerst en iTunes in zijn eigen volgorde erachter, zonder naspelers.
List<_Regel> _regels(List<({CatalogTrackHit hit, int rang})> deezer, List<RecTrack> itunes) {
  final uit = <_Regel>[
    for (final d in deezer)
      (artiest: d.hit.artist, titel: d.hit.title, seconden: d.hit.seconden ?? 0, rang: d.rang, album: d.hit.album,
          hoes: d.hit.cover, fragment: d.hit.preview),
    for (final t in itunes)
      (artiest: t.artist, titel: t.title, seconden: t.seconds, rang: 0, album: _albumNaam(t.album), hoes: t.cover,
          fragment: t.preview),
  ].where((r) => !_naspeler(r.titel)).toList();
  // Stabiel: gelijke rang houdt de volgorde van de bron.
  final op = [for (var i = 0; i < uit.length; i++) i]
    ..sort((a, b) => uit[a].rang != uit[b].rang ? uit[b].rang.compareTo(uit[a].rang) : a.compareTo(b));
  return [for (final i in op) uit[i]];
}

/// Eén versie in de maak: de regel die blijft staan, met de hoogste bekendheid van de groep.
class _Groep {
  _Groep(this.sleutel, this.r, {required this.merk, required this.met, required this.rest, required this.samen})
      : rang = r.rang,
        fragment = r.fragment;
  final String sleutel, merk, met, rest;
  final bool samen;
  final int rang;
  _Regel r;
  String? fragment;

  NummerVersie versie({String? merk, String? met, bool naamloos = false}) => NummerVersie(
      artiest: r.artiest, titel: r.titel, merk: merk ?? this.merk, met: met ?? this.met, seconden: r.seconden, rang: rang,
      album: r.album, hoes: r.hoes, fragment: r.fragment ?? fragment, naamloos: naamloos);
}

/// Het merk van een versie onder een iets andere titel: "2.0 · Avicii Extended Remix".
String _familieMerk(_Groep g, String basis) {
  final kaal = g.r.titel.replaceAll(RegExp(r'[\(\[].*$'), '').trim();
  final los = RegExp(r'\S*\d\S*$').firstMatch(kaal)?.group(0) ?? '';
  return [if (los.isNotEmpty) los, if (g.merk.isNotEmpty) g.merk].join(' · ');
}

/// "Alane - EP" en "Alane - Single": zo noemt iTunes de plaat, de map hoort "Alane" te heten.
String _albumNaam(String s) => s.replaceFirst(RegExp(r'\s+-\s+(EP|Single)$'), '');

/// Een naspeler of meezingversie. Een instrumentale versie van de artiest zelf blijft: die kun je vragen.
bool _naspeler(String titel) =>
    nooitOpRadio(titel.replaceAll(RegExp(r'\binstrumenta(?:l|al|le)\b', caseSensitive: false), ''));

/// Welke versie bedoelt [gevraagd] ("Todd Terry mix", "lange versie", leeg = geen genoemd)?
///
/// Elk woord dat iets onderscheidt, moet bij de versie staan; één letter ernaast mag bij een lang woord ("Trowser
/// Enthusiasts"). "Mix", "remix" en "versie" onderscheiden niets: "de Todd Terry remix" past op alle vijf van Todd
/// Terry, en dan kies jij. Past er één precies — "radio edit" op "Radio Edit", niet op "Monster Mix · Radio Edit" — dan
/// die.
VersieKeuze kiesVersie(NummerVersies versies, String gevraagd) {
  final alle = versies.alle;
  if (alle.isEmpty) return const VersieKeuze(VersieOordeel.onbekend);
  final tekst = gevraagd.trim();
  final woorden = versieWoorden(tekst);
  const gewoonWoord = {'gewone', 'gewoon', 'normale', 'normaal', 'original', 'originele', 'origineel', 'album', 'normal', 'standaard'};
  final wil = sterkeWoorden(tekst)..removeWhere(gewoonWoord.contains);
  final vraagtGewoon = woorden.isEmpty || (wil.isEmpty && woorden.any(gewoonWoord.contains));
  if (vraagtGewoon) {
    // "Original mix", en er staat er een die precies zo heet.
    final letterlijk = [
      if (woorden.isNotEmpty)
        for (final v in alle) if (v.merk.isNotEmpty && v.met.isEmpty && merkSleutel(v.merk) == merkSleutel(tekst)) v
    ];
    if (letterlijk.length == 1) return VersieKeuze(VersieOordeel.zeker, keuze: letterlijk.single);
    final g = versies.gewone;
    if (g != null) return VersieKeuze(VersieOordeel.zeker, keuze: g);
    // Geen regel zonder naam: de bekendste, als die zichzelf een radio-, video- of single-uitvoering noemt.
    if (alle.first.rang > 0 && isGewoonGenoemd(alle.first.merk, alle.first.met)) {
      return VersieKeuze(VersieOordeel.zeker, keuze: alle.first);
    }
    if (alle.length == 1) return VersieKeuze(VersieOordeel.zeker, keuze: alle.first);
    return VersieKeuze(VersieOordeel.meer, mogelijk: alle);
  }
  Set<String> van(NummerVersie v) => sterkeWoorden('${v.merk} ${v.met}');
  List<NummerVersie> passend(List<NummerVersie> uit) => wil.isEmpty
      // Alleen "de remix": alles wat een mix is, en geen radio-edit of liveopname.
      ? [for (final v in uit) if (mixWoord.hasMatch(v.merk) && !sterkeWoorden(v.merk).contains('live')) v]
      : [
          for (final v in uit)
            if (van(v) case final heeft when wil.every((w) => bevatWoord(heeft, w))) v
        ];
  var past = passend(alle);
  if (past.isEmpty) past = passend(versies.familie);
  if (past.isEmpty) {
    // "De extended" van Sandstorm heet bij Deezer gewoon "Sandstorm" en duurt 7:26: de lange zonder naam vooraan.
    final g = versies.gewone?.seconden ?? 0;
    final lang = [
      if (wil.length == 1 && wil.first == 'extended' && g > 0)
        for (final v in alle) if (v.naamloos && v.seconden >= g + 60) v
    ];
    return VersieKeuze(VersieOordeel.onbekend,
        mogelijk: lang.isEmpty ? alle : [...lang, for (final v in alle) if (!lang.contains(v)) v]);
  }
  // "Extended" zegt niet van wie: staat er alleen een van Avicii, dan is dat niet vanzelf wat je bedoelt.
  if (past.length == 1) {
    final erbij = van(past.first).where((w) => !bevatWoord(wil, w) && !kVersieSoorten.contains(w) && !RegExp(r'^\d+$').hasMatch(w));
    return wil.every(kVersieSoorten.contains) && erbij.isNotEmpty
        ? VersieKeuze(VersieOordeel.meer, mogelijk: past)
        : VersieKeuze(VersieOordeel.zeker, keuze: past.first);
  }
  if (wil.isNotEmpty) {
    final precies = [for (final v in past) if (van(v).length == wil.length) v];
    // "Radio edit" is precies de Radio Edit. Maar "Todd Terry" is niet vanzelf zijn "Todd Terry Remix" als er ook een
    // Club Mix en een Lite Mix van hem zijn — tenzij je het woord erbij zei.
    if (precies.length == 1 &&
        (wil.every(kVersieSoorten.contains) || merkSleutel(precies.first.merk) == merkSleutel(tekst))) {
      return VersieKeuze(VersieOordeel.zeker, keuze: precies.first);
    }
    if (precies.isNotEmpty) past = [...precies, for (final v in past) if (!precies.contains(v)) v];
  }
  return VersieKeuze(VersieOordeel.meer, mogelijk: past);
}
