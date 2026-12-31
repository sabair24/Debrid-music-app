/// Van een gevraagd nummer of album naar wat er echt bestaat: Deezer en iTunes samen.
///
/// Het taalmodel leest alleen je zin (`opdracht.dart`). Of het nummer bestaat, van wie het is en welke mixen er zijn,
/// staat in de catalogi — en past er niet precies één, dan vraagt de app het jou (Saber, 16-12-2026: meteen doen als
/// het zeker is, "bij twijfel over naam of mix eerst vragen").
library;

import 'catalog.dart' show CatalogAlbumHit, CatalogTrackHit;
import 'nummer_versies.dart';
import 'opdracht.dart';
import 'radiokeuze.dart' show artiestDelen, basisTitel, vouw, zelfdeArtiest;
import 'recommend.dart' show RecTrack;
import 'versie_woorden.dart';
import 'versie_zeef.dart' show titelLijkt;

/// Zoveel bekender moet de eerste artiest zijn om te kiezen als je geen artiest noemde.
///
/// Gemeten op 17-12-2026 bij Deezer (rang tot een miljoen), 26 titels: "Children" Robert Miles 822.000 tegen 603.000,
/// "Insomnia" Faithless 767.000 tegen 650.000, "Believe" Cher 863.000 tegen 656.000 — duidelijk. "Stay" (Rihanna
/// 958.000, The Kid LAROI 944.000), "Hello" (95.000 verschil) en "One" (U2 of Metallica) niet: die vraagt de app.
const int kDuidelijkBekender = 100000;

enum VondstSoort {
  /// Precies één: [VersieVondst.keuze].
  zeker,

  /// Er passen meer versies: kies uit [VersieVondst.mogelijk].
  kiesVersie,

  /// De mix die je noemde staat nergens: alle andere staan in [VersieVondst.mogelijk].
  mixOnbekend,

  /// Meer artiesten hebben dit nummer: kies uit [VersieVondst.lijkt].
  vanWie,

  /// Niet precies gevonden, of het model twijfelde aan de naam: kies uit [VersieVondst.lijkt].
  bedoelJe,

  niets,

  /// Geen van beide catalogi antwoordde.
  geenNet,
}

class VersieVondst {
  const VersieVondst(this.soort,
      {this.versies = const NummerVersies([]), this.keuze, this.mogelijk = const [], this.lijkt = const []});
  final VondstSoort soort;
  final NummerVersies versies;
  final NummerVersie? keuze;
  final List<NummerVersie> mogelijk;

  /// Nummers om uit te kiezen, per artiest één. Bij [VondstSoort.kiesVersie]: wie het nog meer heeft, als deze artiest de
  /// gewone versie niet heeft.
  final List<CatalogTrackHit> lijkt;
}

/// Wat Deezer op een vraag gaf, met de bekendheid van elk nummer.
typedef DeezerTreffers = List<({CatalogTrackHit hit, int rang})>;

typedef _Bron = ({DeezerTreffers d, List<RecTrack> i});

class VersieZoeker {
  VersieZoeker({required this.deezer, required this.itunes});

  /// Alles wat Deezer op een vraag geeft (`CatalogService.zoekVersies`); null = geen antwoord.
  final Future<DeezerTreffers?> Function(String vraag) deezer;

  /// Alles wat iTunes op een vraag geeft (`ItunesZoeker.zoek`, honderd); null = geen antwoord.
  final Future<List<RecTrack>?> Function(String vraag) itunes;

  Future<VersieVondst> vind(OpdrachtItem item) async {
    final titel = item.titel.trim();
    if (titel.isEmpty) return const VersieVondst(VondstSoort.niets);
    final artiest = item.artiest.trim();
    final eerst = await _haal([artiest.isNotEmpty ? artiest : item.gok.trim(), titel]);
    if (eerst == null) return const VersieVondst(VondstSoort.geenNet);
    if (artiest.isNotEmpty) {
      final versies = voegVersiesSamen(eerst.d, eerst.i, artiest: artiest, titel: titel);
      if (versies.alle.isNotEmpty) {
        // Het model twijfelde aan wat je zei: dan eerst vragen, ook al bestaat het.
        if (!item.zeker) return VersieVondst(VondstSoort.bedoelJe, versies: versies, lijkt: [versies.alle.first.treffer]);
        final v = await _kies(item, artiest, versies, eerst);
        // Van hem bestaat het alleen live of als remix: wie heeft dan de gewone? "Don't Leave Me This Way" van Jimmy
        // Somerville is bij beide winkels alleen live; de gewone is van zijn groep (verbeter_naam.dart).
        if (v.soort != VondstSoort.kiesVersie || versies.alle.any((x) => x.gewoon)) return v;
        return VersieVondst(v.soort, versies: v.versies, mogelijk: v.mogelijk, lijkt: _perArtiest(eerst, titel));
      }
      // Niet van deze artiest, of anders geschreven.
      final los = await _haal([titel]);
      final samen = los == null ? eerst : _samen(eerst, los);
      final wie = _perArtiest(samen, titel);
      final eerste = _eersteTreffers(eerst);
      // Van de genoemde artiest, met een titel die erop lijkt: die eerst. "Free from desire" van Gala heet zo bij acht
      // anderen, en dan viel haar "Freed from Desire" buiten de lijst (31-12-2026).
      final van = [for (final t in eerste) if (zelfdeArtiest(t.artist, artiest) && titelLijkt(titel, t.title)) t];
      final lijkt = [
        ...van,
        for (final t in wie) if (!van.any((w) => _zelfdeNummer(w, t))) t,
        for (final t in eerste) if (!van.contains(t) && !wie.any((w) => _zelfdeNummer(w, t))) t,
      ];
      return lijkt.isEmpty
          ? const VersieVondst(VondstSoort.niets)
          : VersieVondst(VondstSoort.bedoelJe, lijkt: lijkt.take(8).toList());
    }

    // Geen artiest genoemd: van wie is het?
    final los = item.gok.trim().isEmpty ? eerst : await _haal([titel]);
    final samen = los == null || identical(los, eerst) ? eerst : _samen(eerst, los);
    final wie = wieZingt(samen.d, samen.i, titel);
    if (wie.isEmpty) {
      final lijkt = _eersteTreffers(samen);
      return lijkt.isEmpty ? const VersieVondst(VondstSoort.niets) : VersieVondst(VondstSoort.bedoelJe, lijkt: lijkt);
    }
    // "De Tiësto remix van Adagio for Strings": die staat bij Tiësto zelf, zonder het woord remix.
    final genoemd = sterkeWoorden(item.versie);
    final uitMix = [
      for (final w in wie)
        if (sterkeWoorden(w.artiest) case final naam when naam.isNotEmpty && naam.every((x) => bevatWoord(genoemd, x))) w
    ];
    if (uitMix.length == 1) {
      final van = uitMix.single.artiest;
      final versies = await _versiesVan(van, titel, samen);
      if (versies.versies.alle.isNotEmpty) {
        final rest = genoemd.where((w) => !bevatWoord(sterkeWoorden(van), w)).join(' ');
        return _kies(item, van, versies.versies, versies.bron, gevraagd: rest);
      }
    }
    final voorsprong = wie.length < 2 || wie.first.rang - wie[1].rang >= kDuidelijkBekender;
    final gok = item.gok.trim();
    if (voorsprong && (gok.isEmpty || zelfdeArtiest(wie.first.artiest, gok))) {
      final van = wie.first.artiest;
      final versies = await _versiesVan(van, titel, samen);
      if (versies.versies.alle.isNotEmpty) return _kies(item, van, versies.versies, versies.bron);
    }
    final lijkt = _perArtiest(samen, titel);
    // Wat het model dacht, vooraan: "Vogue" is bij Deezer eerst van Don Toliver.
    final i = gok.isEmpty ? -1 : lijkt.indexWhere((t) => zelfdeArtiest(t.artist, gok));
    if (i > 0) lijkt.insert(0, lijkt.removeAt(i));
    return VersieVondst(VondstSoort.vanWie, lijkt: lijkt.take(8).toList());
  }

  Future<({NummerVersies versies, _Bron bron})> _versiesVan(
      String artiest, String titel, _Bron al) async {
    final meer = await _haal([artiest, titel]);
    final bron = meer == null ? al : _samen(meer, al);
    return (versies: voegVersiesSamen(bron.d, bron.i, artiest: artiest, titel: titel), bron: bron);
  }

  Future<VersieVondst> _kies(
      OpdrachtItem item, String artiest, NummerVersies versies, _Bron bron,
      {String? gevraagd}) async {
    final wens = gevraagd ?? item.versie;
    var alle = versies;
    var k = kiesVersie(alle, wens);
    // Een mix staat niet altijd tussen de honderd eerste: "Easy On Me" met Chris Stapleton komt pas als je zijn naam
    // mee vraagt.
    if (k.oordeel == VersieOordeel.onbekend && sterkeWoorden(wens).isNotEmpty) {
      final woorden = [
        for (final w in vouw(rechteTekens(wens).toLowerCase()).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
          if (w.length > 1 && !kZwakkeVersiewoorden.contains(w)) w
      ];
      final meer = await _haal([artiest, item.titel, ...woorden]);
      if (meer != null) {
        final b = _samen(bron, meer);
        final v = voegVersiesSamen(b.d, b.i, artiest: artiest, titel: item.titel);
        if (v.alle.isNotEmpty) {
          alle = v;
          k = kiesVersie(alle, wens);
        }
      }
    }
    return switch (k.oordeel) {
      VersieOordeel.zeker => VersieVondst(VondstSoort.zeker, versies: alle, keuze: k.keuze),
      VersieOordeel.meer => VersieVondst(VondstSoort.kiesVersie, versies: alle, mogelijk: k.mogelijk),
      VersieOordeel.onbekend => VersieVondst(VondstSoort.mixOnbekend, versies: alle, mogelijk: k.mogelijk),
    };
  }

  /// Beide catalogi tegelijk. Null als geen van beide antwoordde.
  Future<_Bron?> _haal(List<String> delen) async {
    final vraag = delen.where((d) => d.isNotEmpty).join(' ');
    Future<T?> veilig<T>(Future<T?> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null;
      }
    }

    final (d, i) = await (veilig(() => deezer(vraag)), veilig(() => itunes(vraag))).wait;
    if (d == null && i == null) return null;
    return (d: d ?? const [], i: i ?? const []);
  }

  static _Bron _samen(
          _Bron a, _Bron b) =>
      (d: [...a.d, ...b.d], i: [...a.i, ...b.i]);

  /// Per artiest die dit nummer heeft, zijn gewone versie (of wat er is), de bekendste eerst.
  static List<CatalogTrackHit> _perArtiest(_Bron bron, String titel) => [
        for (final w in wieZingt(bron.d, bron.i, titel).take(8))
          if (voegVersiesSamen(bron.d, bron.i, artiest: w.artiest, titel: titel).alle.firstOrNull case final v?) v.treffer
      ];

  /// De eerste treffers, elk nummer één keer — voor "Bedoel je …?" als niets precies past.
  static List<CatalogTrackHit> _eersteTreffers(_Bron bron) {
    final uit = <CatalogTrackHit>[];
    for (final t in [
      for (final d in bron.d) d.hit,
      for (final r in bron.i)
        CatalogTrackHit(r.title, r.artist, r.cover, album: r.album, seconden: r.seconds > 0 ? r.seconds : null, preview: r.preview)
    ]) {
      if (uit.any((u) => _zelfdeNummer(u, t))) continue;
      uit.add(t);
      if (uit.length >= 6) break;
    }
    return uit;
  }

  static bool _zelfdeNummer(CatalogTrackHit a, CatalogTrackHit b) =>
      basisTitel(a.title) == basisTitel(b.title) && zelfdeArtiest(a.artist, b.artist);
}

/// Welke plaat bedoel je? [hits]: de treffers bij Deezer, in zijn volgorde.
///
/// [keuze] als er precies één titel past; anders [mogelijk] om uit te kiezen ("Thriller", "Thriller 40", …). Leeg:
/// niets.
({CatalogAlbumHit? keuze, List<CatalogAlbumHit> mogelijk}) kiesAlbum(List<CatalogAlbumHit> hits, OpdrachtItem item) {
  final wil = _albumSleutel(item.titel);
  if (wil.isEmpty) return (keuze: null, mogelijk: const []);
  final artiest = item.artiest.trim();
  final van = [for (final h in hits) if (artiest.isEmpty || zelfdeArtiest(h.artist, artiest)) h];
  // Een single of ep met dezelfde naam achteraan: je vroeg de plaat.
  final op = [...van.where((h) => h.album.recordType == 'album'), ...van.where((h) => h.album.recordType != 'album')];
  final versie = sterkeWoorden(item.versie);
  final past = [
    for (final h in op)
      if (_albumSleutel(h.album.title) case final heeft
          when heeft == wil || heeft.startsWith('$wil ') || (versie.isNotEmpty && heeft.contains(wil)))
        h
  ];
  if (past.isEmpty) return (keuze: null, mogelijk: op.take(6).toList());
  if (versie.isNotEmpty) {
    final metVersie = [for (final h in past) if (versie.every((w) => bevatWoord(sterkeWoorden(h.album.title), w))) h];
    return metVersie.length == 1
        ? (keuze: metVersie.single, mogelijk: past)
        : (keuze: null, mogelijk: metVersie.isEmpty ? past : metVersie);
  }
  final precies = [for (final h in past) if (_albumSleutel(h.album.title) == wil) h];
  // Zonder artiest alleen zeker als er maar één artiest zo'n plaat heeft.
  final namen = {for (final h in precies) (artiestDelen(h.artist).toList()..sort()).join('|')};
  final zeker = item.zeker || artiest.isEmpty;
  return precies.isNotEmpty && zeker && (artiest.isNotEmpty || namen.length == 1)
      ? (keuze: precies.first, mogelijk: past)
      : (keuze: null, mogelijk: past.take(8).toList());
}

String _albumSleutel(String s) =>
    vouw(s.toLowerCase()).replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim().replaceFirst(RegExp(r'^the '), '');
