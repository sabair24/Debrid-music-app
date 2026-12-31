/// Wat je bedoelt in je eigen bibliotheek: "speel alane van wes", "zet het album thriller op", "mijn lijst feest".
///
/// Eerst hier, en pas daarna op het internet: wat je al hebt speelt meteen, ook zonder Deezer. Noem je een mix, dan
/// moet het die mix zijn; noem je er geen, dan de gewone — een remix of een liveopname is niet "hetzelfde nummer"
/// (Saber, 16-12-2026: *"hij moet duidelijk verstaan welke mixen en zo ook"*).
library;

import 'models.dart';
import 'opdracht.dart' show OpdrachtItem;
import 'organize.dart' show artistKey, normKey;
import 'radiokeuze.dart' show zelfdeArtiest;
import 'versie_woorden.dart';
import 'versie_zeef.dart' show basisTekst, kVersieMarge;

class EigenVondst {
  const EigenVondst({this.keuze, this.mogelijk = const []});

  /// Dit is hem.
  final Track? keuze;

  /// Meer dan één artiest heeft er een met deze titel: per artiest één nummer.
  final List<Track> mogelijk;
}

/// "De gewone versie" noemt geen mix.
const _gewoneWoorden = {
  'original', 'origineel', 'originele', 'gewone', 'gewoon', 'normale', 'echte', 'album', 'main', 'studio', //
};

/// De woorden van de gevraagde mix die tellen, of leeg als je de gewone wil.
Set<String> gevraagdeMix(String versie) {
  final sterk = {for (final w in sterkeWoorden(versie)) if (!_gewoneWoorden.contains(w)) w};
  if (sterk.isNotEmpty) return sterk;
  // "De remix", zonder te zeggen welke.
  return {for (final w in versieWoorden(versie)) if (w == 'remix' || w == 'rmx') 'remix'};
}

/// Hoe ver staat deze eigen versie van de gewone? 0 is de gewone; vanaf [kGeenGewone] is het een andere uitvoering.
const int kGeenGewone = 3;

int _afstand(Track t) {
  final v = versieUitTitel(t.title);
  final w = versieWoorden('${v.merk} ${v.rest}').toSet();
  if (v.merk.isEmpty) return 0;
  const ver = {
    'live', 'instrumental', 'acappella', 'demo', 'acoustic', 'karaoke', 'slowed', 'nightcore', 'sped', 'orchestral', //
  };
  if (w.any(ver.contains)) return 5;
  final over = {for (final x in w) if (!kZwakkeVersiewoorden.contains(x) && !_gewoneWoorden.contains(x)) x};
  if (over.isEmpty) return w.contains('remix') || w.contains('rmx') ? 4 : 1;
  if (over.every(const {'radio', 'short', 'video', 'vocal'}.contains)) return 1;
  if (over.every(const {'extended', 'club'}.contains) && !w.contains('remix')) return 2;
  return 4;
}

/// Het beste bestand eerst: meer bits, dan meer samples, dan een plaat boven een losse single.
int _besteBestand(Track a, Track b) {
  for (final v in [
    b.bitsPerSample.compareTo(a.bitsPerSample),
    b.sampleRate.compareTo(a.sampleRate),
    (b.album.isEmpty ? 0 : 1).compareTo(a.album.isEmpty ? 0 : 1),
  ]) {
    if (v != 0) return v;
  }
  return 0;
}

bool _bijnaGelijk(String a, String b) {
  final x = a.split(' '), y = b.split(' ');
  if (x.length != y.length) return bijnaZelfdeWoord(x.join(), y.join());
  for (var i = 0; i < x.length; i++) {
    if (!bijnaZelfdeWoord(x[i], y[i])) return false;
  }
  return true;
}

/// Is dit de artiest die je noemde? Ook in een duo, en met een tikfout.
bool isGenoemdeArtiest(String vanNummer, String genoemd) =>
    artistKey(vanNummer) == artistKey(genoemd) ||
    zelfdeArtiest(vanNummer, genoemd) ||
    _bijnaGelijk(artistKey(vanNummer), artistKey(genoemd));

/// Het nummer dat [item] noemt, uit [nummers].
///
/// Leeg als je het niet hebt, of niet in de versie die je vroeg. Noemde je geen artiest en hebben er meer zo'n nummer,
/// dan wint wie het model erbij dacht ([OpdrachtItem.gok]) als die erbij zit, en anders mag je kiezen.
EigenVondst zoekEigenNummer(Iterable<Track> nummers, OpdrachtItem item) {
  final heel = normKey(item.titel), basis = normKey(basisTekst(item.titel));
  if (heel.isEmpty) return const EigenVondst();
  final precies = <Track>[], bijna = <Track>[];
  for (final t in nummers) {
    if (item.artiest.isNotEmpty && !isGenoemdeArtiest(t.artist, item.artiest)) continue;
    final b = normKey(basisTekst(t.title));
    if (b == basis || normKey(t.title) == heel) {
      precies.add(t);
    } else if (_bijnaGelijk(b, basis)) {
      bijna.add(t);
    }
  }
  var raak = precies.isNotEmpty ? precies : bijna;
  if (raak.isEmpty) return const EigenVondst();

  final mix = gevraagdeMix(item.versie);
  if (mix.isNotEmpty) {
    raak = [
      for (final t in raak)
        if (versieUitTitel(t.title) case final v)
          if (versieWoorden('${v.merk} ${v.rest} ${v.gast} ${mix.contains('live') ? t.album : ''}').toSet() case final w)
            if (mix.every((m) => bevatWoord(w, m))) t
    ];
  } else {
    raak = [for (final t in raak) if (_afstand(t) < kGeenGewone) t];
  }
  if (raak.isEmpty) return const EigenVondst();

  Track beste(List<Track> l) => ([...l]..sort((a, b) {
          final v = mix.isEmpty
              ? _afstand(a).compareTo(_afstand(b))
              : versieWoorden(versieUitTitel(a.title).merk)
                  .length
                  .compareTo(versieWoorden(versieUitTitel(b.title).merk).length);
          return v != 0 ? v : _besteBestand(a, b);
        }))
      .first;

  if (item.artiest.isNotEmpty) return EigenVondst(keuze: beste(raak));
  final perArtiest = <String, List<Track>>{};
  for (final t in raak) {
    (perArtiest[artistKey(t.artist)] ??= []).add(t);
  }
  if (item.gok.isNotEmpty) {
    for (final l in perArtiest.values) {
      if (isGenoemdeArtiest(l.first.artist, item.gok)) return EigenVondst(keuze: beste(l));
    }
    return EigenVondst(mogelijk: [for (final l in perArtiest.values) beste(l)]);
  }
  if (perArtiest.length == 1) return EigenVondst(keuze: beste(raak));
  return EigenVondst(mogelijk: [for (final l in perArtiest.values) beste(l)]);
}

/// Heb je deze versie al, ook als ze bij jou anders heet? "Don't Leave Me This Way (with Sarah Jane Morris)" van The
/// Communards stond in de bibliotheek als "Communards* With Sarah Jane Morris feat. …" (Saber, 31-12-2026), en zou
/// opnieuw gedownload zijn. Een andere lengte is een andere opname.
Track? eigenVersie(Iterable<Track> nummers, String artiest, String titel, {int seconden = 0}) => zoekEigenNummer([
      for (final t in nummers)
        if (seconden <= 0 || t.duration == null || (t.duration!.inSeconds - seconden).abs() <= kVersieMarge) t
    ], OpdrachtItem(artiest: artiest, titel: titel, versie: versieUitTitel(titel).merk))
    .keuze;

/// De nummers van de plaat die [item] noemt, in volgorde, of leeg als je haar niet hebt. Van twee persingen de volste.
/// Zonder titel ("het laatste album van Stromae"): je nieuwste van die artiest.
List<Track> zoekEigenPlaat(Iterable<Album> albums, OpdrachtItem item) {
  final wil = normKey(basisTekst(item.titel));
  if (wil.isEmpty) {
    if (item.artiest.isEmpty) return const [];
    final van = [
      for (final a in albums)
        if (!a.isSingle && a.tracks.isNotEmpty && isGenoemdeArtiest(a.artist, item.artiest)) a
    ]..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
    return van.isEmpty ? const [] : List.of(van.first.tracks);
  }
  Album? uit;
  var beste = 0;
  for (final a in albums) {
    if (a.isSingle || a.tracks.isEmpty) continue;
    final wie = item.artiest.isNotEmpty ? item.artiest : item.gok;
    final vanWie = wie.isEmpty || isGenoemdeArtiest(a.artist, wie);
    if (item.artiest.isNotEmpty && !vanWie) continue;
    final t = normKey(basisTekst(a.title));
    final past = t == wil ? 2 : (_bijnaGelijk(t, wil) ? 1 : 0);
    if (past == 0) continue;
    final score = past * 1000000 + (vanWie ? 100000 : 0) + a.tracks.length;
    if (score > beste) {
      beste = score;
      uit = a;
    }
  }
  return uit == null ? const [] : List.of(uit.tracks);
}

/// Alles wat je van [artiest] hebt. Eerst op de hele naam; alleen als dat niets geeft ook in een duo.
List<Track> zoekEigenArtiest(Iterable<Track> nummers, String artiest) {
  final k = artistKey(artiest);
  if (k.isEmpty) return const [];
  final precies = [for (final t in nummers) if (artistKey(t.artist) == k) t];
  return precies.isNotEmpty ? precies : [for (final t in nummers) if (isGenoemdeArtiest(t.artist, artiest)) t];
}

const _deelVulling = {
  'de', 'het', 'een', 'van', 'uit', 'in', 'mijn', 'al', 'alle', 'muziek', 'nummers', 'nummer', 'liedjes', 'songs',
  'the', 'of', 'from', 'my', 'all', 'music', 'tracks', 'jaren', 'jaar', 'genre', //
};
const _tientallen = {
  'vijftig': 50, 'zestig': 60, 'zeventig': 70, 'tachtig': 80, 'negentig': 90, 'fifties': 50, 'sixties': 60,
  'seventies': 70, 'eighties': 80, 'nineties': 90, 'nul': 0, 'noughties': 0, //
};

/// Het deel van je bibliotheek dat je noemt: "jazz", "jaren 90", "eurodance uit de jaren 90", "2019". Leeg: alles.
/// Null als de app niet weet hoe ze dat moet opzoeken ("wat ik nog nooit hoorde").
///
/// Zoals de knop "Shuffle alles": wat je in een verzameling apart houdt, doet niet mee (Saber, 13-12-2026, over kerst:
/// *"wat dit wil ik niet horen in de zomer"*) — tenzij je die verzameling noemt: "al mijn kerstmuziek".
List<Track>? zoekEigenDeel(Iterable<Track> nummers, String deel) {
  int? van, tot;
  final tijdvak = RegExp(r"\bjaren\b|\d0'?s\b", caseSensitive: false).hasMatch(deel);
  final rest = <String>[];
  for (final w in normKey(deel).split(' ')) {
    if (w.isEmpty || _deelVulling.contains(w)) continue;
    final jaar = RegExp(r'^((?:19|20)\d\d)$').firstMatch(w);
    // Enkel "90" is pas een tijdvak met "jaren" erbij: "50 nummers" is dat niet.
    final tiental = _tientallen[w] ??
        int.tryParse(RegExp(tijdvak ? r"^(?:19|20)?(\d0)'?(?:s|er)?$" : r"^(?:19|20)?(\d0)'?(?:s|er)$")
                .firstMatch(w)?[1] ??
            '');
    if (tiental != null) {
      van = (w.startsWith('20') && w.length >= 4) || tiental < 30 ? 2000 + tiental : 1900 + tiental;
      tot = van + 9;
    } else if (jaar != null) {
      van = tot = int.parse(jaar[1]!);
    } else if (w != 's') {
      rest.add(w);
    }
  }
  final wil = rest.join(' '), dicht = rest.join();
  // Elk genre apart ("Rap/Hip Hop", "Pop, Rock"), en "hip hop" is "Hiphop".
  final genres = <String, bool>{};
  bool isGenre(String? g) => genres.putIfAbsent(g ?? '', () {
        for (final x in (g ?? '').split(RegExp(r'[,;/|]'))) {
          final k = normKey(x);
          if (k.replaceAll(' ', '') == dicht || ' $k '.contains(' $wil ')) return true;
        }
        return false;
      });
  final uit = [
    for (final t in nummers)
      if (van == null || (t.year != null && t.year! >= van && t.year! <= tot!))
        if (switch (t.verzameling) {
          null => wil.isEmpty || isGenre(t.genre),
          final v => wil.isNotEmpty && normKey(v).contains(wil),
        })
          t
  ];
  return uit.isEmpty && wil.isNotEmpty ? null : uit;
}

const _nieuwWoorden = {
  'nieuw', 'nieuwe', 'nieuwste', 'laatst', 'laatste', 'recent', 'recente', 'recentste', 'toegevoegd', 'toegevoegde',
  'aanwinst', 'aanwinsten', 'new', 'newest', 'latest', 'last', 'recently', 'added', //
};

/// "Mijn nieuwste muziek", "mijn laatst toegevoegde jazz": wat er het laatst bij kwam, de nieuwste plaat eerst, zoals
/// Recent toegevoegd ([Album.addedMs]). Null als hij daar niet om vraagt ("new wave" is een genre).
List<Track>? zoekNieuwste(Iterable<Track> nummers, Iterable<Album> platen, String deel, {int max = 50}) {
  final woorden = deel.split(RegExp(r'\s+'));
  bool nieuw(String w) => _nieuwWoorden.contains(normKey(w));
  if (!woorden.any(nieuw) || zoekEigenDeel(nummers, deel) != null) return null;
  final van = zoekEigenDeel(nummers, [for (final w in woorden) if (!nieuw(w)) w].join(' '));
  if (van == null) return null;
  final mag = {for (final t in van) t.path};
  final opDag = [...platen]..sort((a, b) => b.addedMs.compareTo(a.addedMs));
  return [for (final a in opDag) for (final t in a.tracks) if (mag.contains(t.path)) t].take(max).toList();
}

const _lijstWoorden = {
  'mijn', 'm', 'n', 'de', 'het', 'lijst', 'lijstje', 'afspeellijst', 'playlist', 'verzameling', 'my', 'the', //
  'collectie',
};

/// Welke van [namen] je bedoelt met [genoemd] ("mijn lijst feest"): één als het zeker is, meer als je moet kiezen.
List<int> zoekLijst(String genoemd, List<String> namen) {
  String kern(String s) {
    final w = [for (final x in normKey(s).split(' ')) if (x.isNotEmpty && !_lijstWoorden.contains(x)) x];
    return w.isEmpty ? normKey(s) : w.join(' ');
  }

  final wil = kern(genoemd);
  if (wil.isEmpty) return const [];
  final k = [for (final n in namen) kern(n)];
  for (final past in <bool Function(String)>[
    (n) => n == wil,
    (n) => _bijnaGelijk(n, wil),
    (n) => n.split(' ').toSet().containsAll(wil.split(' ')),
    (n) => n.isNotEmpty && wil.split(' ').toSet().containsAll(n.split(' ')),
  ]) {
    final raak = [for (var i = 0; i < k.length; i++) if (past(k[i])) i];
    if (raak.isNotEmpty) return raak;
  }
  return const [];
}
