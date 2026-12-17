/// Namen uit je eigen bibliotheek die klinken zoals wat het toestel verstond.
///
/// Een spraakherkenner schrijft een naam die hij niet kent op zijn klank: "sjegie", "kwien", "rasjied taha". Het model
/// herkent dat maar soms (gemeten op 17-12-2026), maar de meeste artiesten die je noemt staan al in je bibliotheek. Wat
/// daar net zo klinkt, gaat als hint mee met de zin: gratis, en het model kiest zelf of het past.
library;

import 'radiokeuze.dart' show vouw;

const _i = 'i', _a = 'a', _o = 'o';

/// Hoe [s] klinkt, in een handvol tekens: "Khaled" en "calet" worden allebei "kalit".
///
/// Drie klinkers (i, a, o), geen h, en d=t, v=f, z=s, b=p en g=k: precies wat een herkenner door elkaar haalt.
String klank(String s) {
  final t = vouw(s.toLowerCase()).replaceAll(RegExp(r"[^a-z0-9]+"), '');
  final uit = StringBuffer();
  var vorige = '';
  void zet(String k) {
    for (var n = 0; n < k.length; n++) {
      if (k[n] == vorige) continue;
      uit.write(vorige = k[n]);
    }
  }

  var i = 0;
  while (i < t.length) {
    final drie = i + 3 <= t.length ? t.substring(i, i + 3) : '';
    final twee = i + 2 <= t.length ? t.substring(i, i + 2) : '';
    final na = i + 1 < t.length ? t[i + 1] : '';
    if (_drie[drie] case final k?) {
      zet(k);
      i += 3;
    } else if (twee == 'ch') {
      // "Christina" met een k, "Cheb" en "Rachid" met een sj.
      zet(i + 2 < t.length && 'rln'.contains(t[i + 2]) ? 'k' : 'S');
      i += 2;
    } else if (_twee[twee] case final k?) {
      zet(k);
      i += 2;
    } else {
      final c = t[i];
      // De stomme e achteraan: "Alane", "Darude".
      final stil = c == 'e' && i == t.length - 1 && uit.length > 2;
      if (!stil) zet(c == 'c' ? (na.isNotEmpty && 'eiy'.contains(na) ? 's' : 'k') : (_een[c] ?? c));
      i++;
    }
  }
  // "Wes" of "west": die laatste t hoor je niet.
  final k = uit.toString();
  return k.length > 3 && k.endsWith('st') ? k.substring(0, k.length - 1) : k;
}

const _drie = {'sch': 'S', 'tch': 'S', 'eau': _o};
const _twee = {
  'sj': 'S', 'sh': 'S', 'tj': 'S', 'ph': 'f', 'th': 't', 'kh': 'k', 'ck': 'k', 'qu': 'kw', //
  'oe': _o, 'oo': _o, 'ou': _o, 'au': _o, 'eu': _o, 'ee': _i, 'ea': _i, 'ie': _i, 'ei': _i, 'ij': _i, 'ai': _i, //
  'ay': _i, 'ey': _i, 'ah': _a,
};
const _een = {
  'e': _i, 'i': _i, 'y': _i, 'j': _i, 'a': _a, 'o': _o, 'u': _o, 'h': '', 'd': 't', 'v': 'f', 'z': 's', 'b': 'p', //
  'g': 'k', 'q': 'k', 'x': 'ks',
};

bool _klinker(String c) => c == _i || c == _a || c == _o;

/// 1 = klinkt hetzelfde, 0 = helemaal anders. Een andere klinker telt licht, een andere medeklinker vol.
double klinktZoals(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  final langste = a.length > b.length ? a.length : b.length;
  if ((a.length - b.length).abs() > langste * .4) return 0;
  double weg(String c) => _klinker(c) ? .5 : 1;
  var rij = List<double>.filled(b.length + 1, 0);
  for (var j = 1; j <= b.length; j++) {
    rij[j] = rij[j - 1] + weg(b[j - 1]);
  }
  for (var i = 1; i <= a.length; i++) {
    final nieuw = List<double>.filled(b.length + 1, 0)..[0] = rij[0] + weg(a[i - 1]);
    for (var j = 1; j <= b.length; j++) {
      final x = a[i - 1], y = b[j - 1];
      final ruil = rij[j - 1] + (x == y ? 0 : (_klinker(x) && _klinker(y) ? .4 : 1));
      final eruit = rij[j] + weg(x), erin = nieuw[j - 1] + weg(y);
      nieuw[j] = ruil < eruit ? (ruil < erin ? ruil : erin) : (eruit < erin ? eruit : erin);
    }
    rij = nieuw;
  }
  return 1 - rij[b.length] / langste;
}

/// Woorden van de opdracht zelf: die zijn nooit een naam op hun eentje.
const _opdrachtWoorden = {
  'speel', 'speelt', 'zet', 'doe', 'download', 'downloaden', 'haal', 'zoek', 'pak', 'geef', 'maak', 'play', 'get', //
  'put', 'add', 'van', 'by', 'from', 'de', 'het', 'een', 'the', 'a', 'in', 'op', 'on', 'to', 'for', 'voor', //
  'mij', 'me', 'my', 'mijn', 'ik', 'wil', 'graag', 'eens', 'even', 'nog', 'ook', 'en', 'and', 'met', 'with', 'hierna', //
  'daarna', 'straks', 'next', 'now', 'nu', 'mix', 'miks', 'remix', 'versie', 'version', 'extended', 'live', 'nummer', //
  'album', 'plaat', 'song', 'lijst', 'alles', 'iets', 'muziek', 'music', 'radio', 'keuken', 'kantoor', 'hal', 'kamer', //
  'volume', 'zachter', 'harder', 'stiller', 'luider', 'door', 'elkaar', 'achteraan', 'wachtrij', 'dit', //
};

/// Zo goed moet een artiest lijken als er ook een titel van hem in de zin zit, en zo goed die titel.
const double kKlinktArtiest = .8, kKlinktTitel = .75;

/// Zo goed moet een artiest lijken op zijn eentje. Een korte naam lijkt al gauw ergens op, en een verkeerde hint is
/// erger dan geen ("mia van gorki" werd Mya van The Korgis): vier tekens moeten precies kloppen ("kwien" = Queen), en
/// korter telt niet.
bool _genoegAlleen(String klank, double score) => klank.length > 3 && score >= (klank.length == 4 ? 1 : .9);

/// Wat er in [bibliotheek] (artiest → zijn titels) klinkt zoals een stuk van [zin], het beste eerst: "Wes — Alane".
///
/// Noemde je een artiest juist, dan gaat het alleen nog om zijn titels. Anders telt een artiest met een titel erbij
/// meer dan een losse naam: twee dingen die allebei kloppen zijn geen toeval. Staat alles er al juist, dan komt er
/// niets.
List<String> klinktInBibliotheek(String zin, Map<String, Iterable<String>> bibliotheek, {int hoogstens = 3}) {
  final woorden = [for (final w in vouw(zin.toLowerCase()).split(RegExp(r"[^a-z0-9']+"))) if (w.isNotEmpty) w];
  // Elk stuk van één tot vijf woorden dat een naam kan zijn, op zijn klank.
  final stukken = <String, String>{};
  for (var i = 0; i < woorden.length; i++) {
    for (var n = 1; n <= 5 && i + n <= woorden.length; n++) {
      final stuk = woorden.sublist(i, i + n);
      if (stuk.every(_opdrachtWoorden.contains) || stuk.last == 'van' || stuk.first == 'van') continue;
      final k = klank(stuk.join());
      if (k.length >= 3) stukken[stuk.join(' ')] = k;
    }
  }
  if (stukken.isEmpty) return const [];
  final kaal = ' ${woorden.join(' ')} ';
  bool staatEr(String naam) =>
      kaal.contains(' ${vouw(naam.toLowerCase()).split(RegExp(r"[^a-z0-9']+")).where((w) => w.isNotEmpty).join(' ')} ');
  double beste(String naam) {
    final k = klank(naam);
    if (k.length < 3) return 0;
    var uit = .0;
    for (final s in stukken.values) {
      final l = klinktZoals(s, k);
      if (l > uit) uit = l;
    }
    return uit;
  }

  // Artiest juist genoemd; artiest en titel; alleen een artiest.
  final genoemd = <_Hint>[], samen = <_Hint>[], alleen = <_Hint>[];
  for (final MapEntry(key: artiest, value: titels) in bibliotheek.entries) {
    final naam = artiest.replaceFirst(RegExp(r'^(the|de|het|les?|los)\s+', caseSensitive: false), '');
    final er = staatEr(naam);
    final score = er ? 1.0 : beste(naam);
    if (score < kKlinktArtiest) continue;
    _Hint? titel;
    var titelStaatEr = false;
    for (final t in titels) {
      final kort = t.replaceFirst(RegExp(r'\s*[(\[].*$'), '').trim();
      if (kort.isEmpty) continue;
      if (staatEr(kort)) {
        titelStaatEr = true;
        break;
      }
      final s = beste(kort);
      if (s >= kKlinktTitel && s > (titel?.score ?? 0)) titel = (tekst: kort, score: s);
    }
    // Artiest en titel juist: er valt niets te raden.
    if (er && titelStaatEr) return const [];
    if (titelStaatEr) {
      samen.add((tekst: artiest, score: score + 1));
    } else if (titel != null) {
      (er ? genoemd : samen).add((tekst: '$artiest — ${titel.tekst}', score: score + titel.score));
    } else if (!er && _genoegAlleen(klank(naam), score)) {
      alleen.add((tekst: artiest, score: score));
    }
  }
  final uit = genoemd.isNotEmpty ? genoemd : (samen.isNotEmpty ? samen : alleen)
    ..sort((a, b) => b.score.compareTo(a.score));
  return [for (final u in uit.take(hoogstens)) u.tekst];
}

typedef _Hint = ({String tekst, double score});
