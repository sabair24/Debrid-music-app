/// Elk liedje van een artiest, en op welke platen van die artiest het staat.
///
/// Saber, 30-12-2026, op de pagina van Angus & Julia Stone: *"wat ik ook zou willen kunnen bij een artist is een bepaald
/// liedje zoeken op hun pagina, want zoals hier zoek ik specifiek naar "paper aeroplane" van deze artiest, ik wil weten op
/// welk album, single ,verzameling enzoverder"* — en: *"zorg ervoor dat je zoekt enkel binnen de artiest, geen album
/// bevoorbeeld van top50 hits cd enzoverder"*.
///
/// **Waar het vandaan komt.** Alle officiële uitgaven op naam van de artiest bij MusicBrainz, met hun tracklijst
/// ([LiedjesBouwer]). Een hits-cd staat op naam van "Various Artists" en zit er dus nooit bij. Eén keer opgehaald en bewaard
/// (`artiest_liedjes_dienst.dart`), daarna zoekt de app zelf, terwijl je typt. De zoekvraag van MusicBrainz kon niet: 0 van
/// de 8 lukten die ochtend ("busy"), en de helft van zijn antwoord zijn verzamelaars van anderen.
library;

import 'discography.dart';
import 'organize.dart' show normKey;
import 'radiokeuze.dart' show basisTitel;
import 'zoek_suggesties.dart' show trefScore, woordenPassen;

/// Eén liedje op één plaat: welk nummer, hoe lang, en op welke uitgave je het vindt.
class LiedOpPlaat {
  LiedOpPlaat({
    required this.titel,
    required this.uitgave,
    this.uitleg = '',
    this.schijf = 0,
    this.nummer = 0,
    this.seconden = 0,
    this.op = 1,
  });

  /// Zoals het op de plaat staat ("Billie Jean (Kanye West mix)").
  final String titel;

  /// Wat MusicBrainz bij de opname zegt ("live: iTunes London Sessions"), of leeg.
  final String uitleg;

  /// Het MusicBrainz-nummer van een uitgave waar het op staat.
  final String uitgave;

  /// De hoeveelste schijf, of 0 als er maar één is.
  final int schijf;
  final int nummer;
  final int seconden;

  /// Op hoeveel uitgaven van deze plaat het staat. Minder dan [LiedPlaat.uitgaven]: niet op elke uitgave.
  final int op;

  /// Een andere uitvoering dan de gewone: live, een remix, een demo, instrumentaal.
  late final bool andereUitvoering = _andereUitvoering.hasMatch('${_tussenHaken(titel)} ${uitleg.toLowerCase()}');

  /// Eén keer uitgerekend: bij een grote artiest gaan er duizenden regels langs per letter die je typt.
  late final String zoekvorm = _zoekVorm(titel);
  late final String sleutel = liedSleutel(titel);
}

/// Eén plaat van de artiest (een releasegroep), met haar liedjes.
class LiedPlaat {
  const LiedPlaat({
    required this.groep,
    required this.titel,
    required this.soort,
    this.datum,
    this.uitgaven = 1,
    this.liedjes = const [],
  });

  /// Het MusicBrainz-nummer van de plaat: hetzelfde als in de discografie.
  final String groep;
  final String titel;
  final String? datum;
  final RecordKind soort;

  /// Hoeveel uitgaven ervan een tracklijst hebben.
  final int uitgaven;
  final List<LiedOpPlaat> liedjes;

  /// Een plaat uit je bibliotheek die MusicBrainz niet noemde ([metEigen]).
  bool get eigen => groep.startsWith(_eigenGroep);

  int? get jaar => switch (datum) {
    final d? when d.length >= 4 => int.tryParse(d.substring(0, 4)),
    _ => null,
  };
}

/// Alles van één artiest.
class ArtiestLiedjes {
  const ArtiestLiedjes(this.platen, {required this.opgehaaldMs, required this.volledig});

  final List<LiedPlaat> platen;
  final int opgehaaldMs;

  /// Alle uitgaven gezien. Onwaar: MusicBrainz hield halverwege op, dus er kan een plaat ontbreken.
  final bool volledig;

  DateTime get opgehaald => DateTime.fromMillisecondsSinceEpoch(opgehaaldMs);

  /// Kort, want een grote artiest heeft duizenden regels en de gsm haalt dit bij de pc.
  Map<String, dynamic> naarJson() => {
    'om': opgehaaldMs,
    'af': volledig,
    'platen': [
      for (final p in platen)
        {
          'g': p.groep,
          't': p.titel,
          if (p.datum != null) 'd': p.datum,
          'k': p.soort.name,
          'u': p.uitgaven,
          'l': [
            for (final l in p.liedjes) [l.titel, l.uitgave, l.schijf, l.nummer, l.seconden, l.op, l.uitleg],
          ],
        },
    ],
  };

  static ArtiestLiedjes? uitJson(Map<String, dynamic> j) {
    final platen = j['platen'];
    if (platen is! List) return null;
    int getal(Object? v) => v is num ? v.toInt() : 0;
    return ArtiestLiedjes(
      [
        for (final p in platen)
          if (p is Map && p['g'] is String && p['t'] is String)
            LiedPlaat(
              groep: p['g'] as String,
              titel: p['t'] as String,
              datum: p['d'] as String?,
              soort: RecordKind.values.where((k) => k.name == p['k']).firstOrNull ?? RecordKind.other,
              uitgaven: getal(p['u']),
              liedjes: [
                for (final l in (p['l'] as List? ?? const []))
                  if (l is List && l.length >= 7)
                    LiedOpPlaat(
                      titel: '${l[0]}',
                      uitgave: '${l[1]}',
                      schijf: getal(l[2]),
                      nummer: getal(l[3]),
                      seconden: getal(l[4]),
                      op: getal(l[5]),
                      uitleg: '${l[6]}',
                    ),
              ],
            ),
      ],
      opgehaaldMs: getal(j['om']),
      volledig: j['af'] == true,
    );
  }
}

/// Maakt van losse uitgaven (zoals MusicBrainz ze geeft) één regel per plaat.
class LiedjesBouwer {
  final _groepen = <String, _Groep>{};
  int _gezien = 0;

  /// Hoeveel uitgaven er al bekeken zijn: waar de volgende vraag begint.
  int get gezien => _gezien;

  void voegToe(List<dynamic> uitgaven) {
    for (final u in uitgaven) {
      _gezien++;
      if (u is! Map) continue;
      final g = u['release-group'], id = u['id'], media = u['media'];
      if (g is! Map || g['id'] is! String || id is! String || media is! List) continue;
      final nummers = [
        for (final (i, m) in media.indexed)
          if (m is Map)
            for (final t in (m['tracks'] as List? ?? const []))
              if (t is Map && '${t['title'] ?? ''}'.trim().isNotEmpty && _opname(t)['video'] != true)
                (
                  schijf: media.length > 1 ? _getal(m['position'], i + 1) : 0,
                  formaat: '${m['format'] ?? ''}',
                  nummer: t,
                ),
      ];
      // Een uitgave zonder tracklijst zegt niet dat het liedje er niet op staat: ze telt niet mee.
      if (nummers.isEmpty) continue;
      final groep = _groepen.putIfAbsent(g['id'] as String, () => _Groep(g, '${u['title'] ?? ''}'));
      groep.uitgaven++;
      final datum = switch (u['date']) {
        final String d when d.isNotEmpty => d,
        _ => '9999',
      };
      final opDeze = <String>{};
      for (final n in nummers) {
        final titel = '${n.nummer['title']}'.trim();
        final uitleg = '${_opname(n.nummer)['disambiguation'] ?? ''}'.trim();
        final sleutel = '${normKey(titel)}|${_andereUitvoering.hasMatch(uitleg.toLowerCase())}';
        final vondst = _Vondst(
          rang: (_formaatRang(n.formaat), datum),
          lied: (uitgaveId: id, schijf: n.schijf, nummer: _getal(n.nummer['position'], 0)),
          titel: titel,
          uitleg: uitleg,
          seconden: (_getal(n.nummer['length'], 0) / 1000).round(),
        );
        final al = groep.liedjes[sleutel];
        if (al == null) {
          groep.liedjes[sleutel] = vondst;
        } else if (vondst.beterDan(al)) {
          groep.liedjes[sleutel] = vondst..op = al.op;
        }
        if (opDeze.add(sleutel)) groep.liedjes[sleutel]!.op++;
      }
    }
  }

  ArtiestLiedjes klaar({required DateTime opgehaald, required bool volledig}) => ArtiestLiedjes(
    [
      for (final e in _groepen.entries)
        LiedPlaat(
          groep: e.key,
          titel: e.value.titel,
          datum: e.value.datum,
          soort: e.value.soort,
          uitgaven: e.value.uitgaven,
          liedjes: [
            for (final v in e.value.liedjes.values)
              LiedOpPlaat(
                titel: v.titel,
                uitleg: v.uitleg,
                uitgave: v.lied.uitgaveId,
                schijf: v.lied.schijf,
                nummer: v.lied.nummer,
                seconden: v.seconden,
                op: v.op,
              ),
          ],
        ),
    ],
    opgehaaldMs: opgehaald.millisecondsSinceEpoch,
    volledig: volledig,
  );

  static int _getal(Object? v, int anders) => v is num ? v.toInt() : anders;
  static Map<dynamic, dynamic> _opname(Map<dynamic, dynamic> t) =>
      t['recording'] is Map ? t['recording'] as Map : const {};
}

class _Groep {
  _Groep(Map<dynamic, dynamic> g, String titelUitgave)
    : titel = switch (g['title']) {
        final String t when t.trim().isNotEmpty => t,
        _ => titelUitgave,
      },
      datum = switch (g['first-release-date']) {
        final String d when d.isNotEmpty => d,
        _ => null,
      },
      soort = kindFromMb('${g['primary-type'] ?? ''}', [
        for (final s in (g['secondary-types'] as List? ?? const [])) '$s',
      ]);
  final String titel;
  final String? datum;
  final RecordKind soort;
  int uitgaven = 0;
  final liedjes = <String, _Vondst>{};
}

class _Vondst {
  _Vondst({required this.rang, required this.lied, required this.titel, required this.uitleg, required this.seconden});
  final (int, String) rang;
  final ({String uitgaveId, int schijf, int nummer}) lied;
  final String titel, uitleg;
  final int seconden;
  int op = 0;

  bool beterDan(_Vondst a) => rang.$1 != a.rang.$1 ? rang.$1 < a.rang.$1 : rang.$2.compareTo(a.rang.$2) < 0;
}

/// Van welke uitgave het nummer en de lengte komen: liever een cd, dan digitaal, dan onbekend, en een LP of cassette alleen
/// als er niets anders is. Een LP telt per kant ("B2"), en daar heb je in de app niets aan.
int _formaatRang(String formaat) {
  final f = formaat.toLowerCase();
  if (f.contains('vinyl') || f.contains('cassette') || f.contains('shellac')) return 3;
  if (f.contains('cd')) return 0;
  return f.contains('digital') ? 1 : 2;
}

/// Woorden die een andere uitvoering aanwijzen. "Radio edit", "single version" en "remastered" niet: dat is het liedje zelf.
final _andereUitvoering = RegExp(
  r'\b(live|unplugged|remix(es|ed)?|rmx|mix(es)?|dub|demos?|instrumentals?|acoustic|akoestisch|karaoke|a ?cc?app?ell?a|'
  r'sessions?|orchestral|reprise|medley|commentary|interview)\b',
);

/// Wat er in een titel tussen haakjes staat of na " - ", in kleine letters: alleen daar zegt een woord iets over de
/// uitvoering. "Live and Let Die" is geen live-opname. "(Album mix)" en "(original mix)" zijn de gewone.
String _tussenHaken(String titel) {
  final t = titel.toLowerCase();
  final delen = [for (final m in RegExp(r'[\(\[]([^\)\]]*)[\)\]]').allMatches(t)) m.group(1)!];
  final streep = t.indexOf(' - ');
  if (streep > 0) delen.add(t.substring(streep + 3));
  return delen
      .where((d) => !RegExp(r'^(original|album|single|radio|stereo|mono|lp|\d{4}) mix$').hasMatch(d.trim()))
      .join(' ');
}

/// Eén plaat waar het gekozen liedje op staat.
class LiedTreffer {
  const LiedTreffer(this.plaat, this.lied);
  final LiedPlaat plaat;
  final LiedOpPlaat lied;

  /// Op elke uitgave van deze plaat. Anders moet je de goede uitgave openen, of je vindt het er niet op.
  bool get overal => lied.op >= plaat.uitgaven;

  /// Bij "Live en remixen": de plaat of de uitvoering is het.
  bool get anders =>
      lied.andereUitvoering ||
      plaat.soort == RecordKind.live ||
      plaat.soort == RecordKind.remix ||
      verborgenSoorten.contains(plaat.soort);
}

/// Eén liedje dat past bij wat je typte, met al zijn platen.
class LiedKeuze {
  LiedKeuze(this.sleutel, this.titel, this.score, this.platen);
  final String sleutel;
  final String titel;
  final double score;
  final List<LiedTreffer> platen;

  /// Het jaar van de eerste plaat waar het op stond, of null.
  int? get eersteJaar {
    int? uit;
    for (final p in platen) {
      final j = p.plaat.jaar;
      if (j != null && (uit == null || j < uit)) uit = j;
    }
    return uit;
  }

  /// De gewone lengte: die van de eerste plaat waar de gewone uitvoering op staat.
  int get seconden =>
      (platen.where((p) => !p.anders && p.lied.seconden > 0).firstOrNull ??
              platen.where((p) => p.lied.seconden > 0).firstOrNull)
          ?.lied
          .seconden ??
      0;
}

/// Hetzelfde liedje, in elke uitvoering: "Billie Jean (Kanye West mix)" en "Billie Jean".
String liedSleutel(String titel) {
  final b = basisTitel(titel);
  return b.isEmpty ? normKey(titel) : b;
}

String _zoekVorm(String s) => normKey(s.replaceAll('&', ' and ').replaceAll('+', ' and '));

/// De liedjes van [lijst] die passen bij wat er getypt is, het beste eerst; bij gelijk wat op de meeste platen staat.
List<LiedKeuze> zoekLiedjes(ArtiestLiedjes lijst, String getypt, {int max = 8}) {
  final q = _zoekVorm(getypt);
  if (q.isEmpty) return const [];
  final per = <String, List<LiedTreffer>>{};
  final scores = <String, double>{};
  for (final p in lijst.platen) {
    final hier = <String, LiedOpPlaat>{};
    for (final l in p.liedjes) {
      final naam = l.zoekvorm;
      var s = trefScore(naam, q);
      if (s < .7) {
        final w = woordenPassen(naam, '', q);
        if (w > s) s = w;
      }
      if (s <= 0) continue;
      final k = l.sleutel;
      // Precies de basistitel getypt ("billie jean"): dan past "Billie Jean (instrumental)" even goed.
      if (k == q.replaceAll(' ', '') || k == q) s = 1;
      if (s > (scores[k] ?? 0)) scores[k] = s;
      // Eén regel per plaat: de gewone uitvoering gaat voor een live of een remix ernaast.
      final al = hier[k];
      if (al == null || (al.andereUitvoering && !l.andereUitvoering)) hier[k] = l;
    }
    hier.forEach((k, l) => (per[k] ??= []).add(LiedTreffer(p, l)));
  }
  final uit = [for (final e in per.entries) LiedKeuze(e.key, _gewoneTitel(e.value), scores[e.key]!, _opDatum(e.value))]
    ..sort((a, b) {
      final s = b.score.compareTo(a.score);
      if (s != 0) return s;
      final n = b.platen.length.compareTo(a.platen.length);
      return n != 0 ? n : a.titel.compareTo(b.titel);
    });
  return uit.length > max ? uit.sublist(0, max) : uit;
}

/// De kortste schrijfwijze die het vaakst voorkomt: "Paper Aeroplane" en niet "Paper Aeroplane (live)".
String _gewoneTitel(List<LiedTreffer> platen) {
  final hoeVaak = <String, int>{};
  for (final p in platen) {
    hoeVaak[p.lied.titel] = (hoeVaak[p.lied.titel] ?? 0) + (p.lied.andereUitvoering ? 1 : 1000);
  }
  return (hoeVaak.entries.toList()
        ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.length.compareTo(b.key.length)))
      .first
      .key;
}

List<LiedTreffer> _opDatum(List<LiedTreffer> l) =>
    l..sort((a, b) => (a.plaat.datum ?? '9999').compareTo(b.plaat.datum ?? '9999'));

/// De platen van een liedje in dezelfde blokken als de discografie, met live en remixen apart (Saber, 30-12-2026:
/// "ingeklapt").
({List<({RecordKind soort, List<LiedTreffer> platen})> blokken, List<LiedTreffer> anders}) verdeelPlaten(LiedKeuze k) {
  final per = <RecordKind, List<LiedTreffer>>{};
  final anders = <LiedTreffer>[];
  for (final p in k.platen) {
    p.anders ? anders.add(p) : (per[p.plaat.soort] ??= []).add(p);
  }
  final soorten = per.keys.toList()..sort((a, b) => kindRank(a).compareTo(kindRank(b)));
  return (blokken: [for (final s in soorten) (soort: s, platen: per[s]!)], anders: anders);
}

const _eigenGroep = 'eigen|';

/// [lijst] met de liedjes uit je eigen platen van deze artiest die MusicBrainz niet kent. Zo vind je wat je hebt altijd, ook
/// als MusicBrainz zwijgt of de artiest niet kent.
ArtiestLiedjes metEigen(
  ArtiestLiedjes? lijst,
  Iterable<({String titel, int? jaar, bool single, Iterable<({String titel, int nummer, int seconden})> nummers})>
  eigen,
) {
  final bekend = {
    for (final p in lijst?.platen ?? const <LiedPlaat>[])
      for (final l in p.liedjes) l.sleutel,
  };
  return ArtiestLiedjes(
    [
      ...?lijst?.platen,
      for (final a in eigen)
        if ([
              for (final n in a.nummers)
                if (!bekend.contains(liedSleutel(n.titel))) n,
            ]
            case final nieuw when nieuw.isNotEmpty)
          LiedPlaat(
            groep: '$_eigenGroep${a.titel}',
            titel: a.titel,
            datum: a.jaar?.toString(),
            soort: a.single ? RecordKind.single : RecordKind.album,
            liedjes: [
              for (final n in nieuw) LiedOpPlaat(titel: n.titel, uitgave: '', nummer: n.nummer, seconden: n.seconden),
            ],
          ),
    ],
    opgehaaldMs: lijst?.opgehaaldMs ?? 0,
    volledig: lijst?.volledig ?? false,
  );
}

String _lengte(int seconden) => '${seconden ~/ 60}:${(seconden % 60).toString().padLeft(2, '0')}';

/// "Staat op 7 platen · eerst in 2006 · 3:45".
String liedZin(LiedKeuze k) {
  final n = k.platen.length, jaar = k.eersteJaar, s = k.seconden;
  return [
    'Staat op $n ${n == 1 ? 'plaat' : 'platen'}',
    if (jaar != null) n == 1 ? '$jaar' : 'eerst in $jaar',
    if (s > 0) _lengte(s),
  ].join(' · ');
}

/// Welke blokken naast elkaar passen op [kolommen] tegels breed: zo staan twee albums, een ep en drie verzamelaars op een
/// breed scherm in één blik, en niet onder elkaar met drie kwart van het scherm leeg. De volgorde blijft.
List<List<T>> blokRijen<T>(List<T> blokken, int Function(T) aantal, int kolommen) {
  final uit = <List<T>>[];
  var vrij = 0;
  for (final b in blokken) {
    final n = aantal(b);
    if (uit.isNotEmpty && n <= vrij) {
      uit.last.add(b);
      vrij -= n;
    } else {
      uit.add([b]);
      vrij = kolommen - n;
    }
  }
  return uit;
}

/// De plaat waar het liedje op komt als je het gewoon downloadt: het eerste album waar het op elke uitgave staat, anders zo'n
/// ep of single, anders de eerste plaat.
LiedTreffer hoofdplaat(LiedKeuze k) {
  final gewoon = [
    for (final p in k.platen)
      if (!p.anders) p,
  ];
  LiedTreffer? eerste(bool Function(LiedTreffer) wil) => gewoon.where(wil).firstOrNull;
  return eerste((p) => p.overal && p.plaat.soort == RecordKind.album) ??
      eerste((p) => p.overal && (p.plaat.soort == RecordKind.ep || p.plaat.soort == RecordKind.single)) ??
      eerste((_) => true) ??
      k.platen.first;
}

/// Welke uitvoering het is, als het niet de gewone is: "Kanye West mix", "Live". Leeg bij de gewone.
String uitvoeringVan(LiedTreffer t) {
  if (t.lied.andereUitvoering) {
    final m = RegExp(r'[\(\[]([^\)\]]+)[\)\]]').allMatches(t.lied.titel).lastOrNull;
    if (m != null) return m.group(1)!.trim();
  }
  if (t.plaat.soort == RecordKind.live || t.lied.uitleg.toLowerCase().startsWith('live')) return 'Live';
  return t.lied.andereUitvoering ? t.lied.uitleg : '';
}

/// De twee regels onder een tegel: jaar en lengte, en waar het op de plaat staat.
(String, String) tegelRegels(LiedKeuze k, LiedTreffer t) {
  final jaar = t.plaat.jaar, s = t.lied.seconden;
  final plek = [
    if (t.anders) uitvoeringVan(t),
    if (t.lied.schijf > 0) 'cd ${t.lied.schijf}',
    if (t.lied.nummer > 0) 'nummer ${t.lied.nummer}',
  ].where((x) => x.isNotEmpty).join(', ');
  return (
    [if (jaar != null) '$jaar', if (s > 0) _lengte(s)].join(' · '),
    plek.isEmpty ? '' : plek[0].toUpperCase() + plek.substring(1),
  );
}
