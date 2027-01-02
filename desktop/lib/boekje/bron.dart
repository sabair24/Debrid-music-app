/// De scans van een boekje bij MusicBrainz en het archief met hoezen, van wie zijn cd's inscant, en als laatste bij Discogs.
library;

import 'dart:io';
import 'dart:typed_data';

import '../album_facts_resolver.dart' show zoekTitelsVoorFeiten;
import '../artwork.dart' show rollenBuitenDeTekendraad;
import '../beeldmaat.dart' show imageSize;
import '../discogs.dart';
import '../musicbrainz.dart';
import '../paths.dart' show appDir;
import '../release_format.dart' show zonderJapansePersingen;
import '../editions.dart' show ScanBron, scanBronVan;
import '../zelfde_plaat.dart';
import 'boekje.dart';
import 'ingescand.dart';
import 'maker.dart';
import 'paren.dart';

class ArchiefBron implements BoekjeBron {
  ArchiefBron(this.mb, this.discogsDienst);

  late final _inscans = Inscans(haal: haal, plek: () => File('$appDir${Platform.pathSeparator}ingescande_cds.json'));

  final MusicBrainzService mb;
  final DiscogsService Function() discogsDienst;

  /// De kleine kopieën van Discogs: ze waren al nodig om te zien wat de cd is.
  final _klein = <String, Uint8List>{};

  /// [werk], en een storing als het leeg terugkwam terwijl MusicBrainz niet antwoordde.
  Future<T> _of<T>(String waar, Future<T> Function() werk, bool Function(T) leeg) async {
    final voor = MusicBrainzService.transportErrors;
    final uit = await werk();
    if (leeg(uit) && MusicBrainzService.transportErrors != voor) throw BoekjeStoring(waar);
    return uit;
  }

  @override
  Future<List<Persing>> persingen(BoekjeVraag v) async {
    final (:eigen, :jouw) = await _eigen(v);
    String streep = '', catno = '';
    bool isEigen(MbRelease r) =>
        (jouw && r.mbid == v.mbid) || (streep.isNotEmpty && kaal(r.barcode) == streep) || (streep.isEmpty && catno.isNotEmpty && kaal(r.catno) == catno);
    // Heet de plaat anders, dan moet de hoes het bewijzen. Zonder voorkant bij de scans kan dat niet.
    Future<List<Persing>> uit(String groep, {required bool zeker}) async => [
      for (final r in zonderJapansePersingen(await _of('persingen', () => mb.editionsOf(groep), (l) => l.isEmpty), (r) => r.country))
        if (isCd(r.format) && (zeker || v.hoes != null && (r.scanStand?.voor ?? false)))
          (id: r.mbid, eigen: isEigen(r), aantal: r.scanStand?.aantal ?? 0, groep: groep),
    ];

    final groep = eigen?.releaseGroupId ?? '';
    final alle = groep.isEmpty ? <Persing>[] : await uit(groep, zeker: jouw);
    // Hangt je album aan een plaat zonder scans, dan kan die koppeling fout zijn: HIStory hing aan een bootleg uit Manila
    // (31-12-2026). De maker vergelijkt de hoes, dus een andere plaat met dezelfde naam komt er niet door.
    if (!jouw || groep.isEmpty || v.hoes != null && alle.every((p) => p.aantal < _minsteScans)) {
      final d = discogsDienst();
      if (v.discogs != null && d.available) {
        final u = await d.edition(v.artiest, v.album, expectedTracks: v.nummers, pinned: v.discogs);
        if (u != null && isJouwUitgave(v, u)) {
          streep = kaal(u.barcode);
          catno = kaal(u.catno);
        }
      }
      for (final ander in await _opTitel(v)) {
        if (ander.id != groep) alle.addAll(await uit(ander.id, zeker: ander.zeker));
      }
    }
    return rangschik(alle);
  }

  /// De persing bij dit album, en of het wel jouw plaat is. *janet.* (1993) hing aan *Janet Jackson* (1982) en kreeg daar het
  /// boekje van (01-01-2027).
  Future<({MbRelease? eigen, bool jouw})> _eigen(BoekjeVraag v) async {
    if ((v.mbid ?? '').isEmpty) return (eigen: null, jouw: false);
    final r = await _of('persing', () => mb.release(v.mbid!), (r) => r == null);
    return (eigen: r, jouw: r != null && (v.vast == 'mb:${v.mbid}' || zelfdePlaatTitel(v.album, r.title)));
  }

  /// Is deze uitgave bij Discogs jouw plaat? Bij "Various" alleen als er een nummer van jou op staat, en dan kent je album haar
  /// al: "The Greatest Hits" van iedereen is niet die van Ricky Martin.
  static bool isJouwUitgave(BoekjeVraag v, DiscogsEdition u) =>
      v.vast == 'rel:${u.releaseId}' ||
      (u.titel.isEmpty || zelfdePlaatTitel(v.album, u.titel)) &&
          zelfdePlaatArtiest(v.artiest, v.album, u.artiest) &&
          (v.discogs == u.releaseId || !isVerzamelArtiest(u.artiest));

  /// Met minder scans is er zeker geen boekje.
  static const _minsteScans = 3;

  /// Zoveel platen met dezelfde naam zijn het vragen waard.
  static const _zelfdeNaam = 3;

  /// [zeker]: hij heet zoals jouw album, en er is geen tweede die zo heet. Van Jon Secada zijn er twee "Jon Secada": een lp uit
  /// 1988 en de cd van 1992. De eerste kwam altijd bovenaan, en daar is geen boekje van (02-01-2027).
  Future<List<({String id, bool zeker})>> _opTitel(BoekjeVraag v) async {
    for (final titel in zoekTitelsVoorFeiten(v.album)) {
      final l = await _of('groepen', () => mb.searchReleaseGroups(titel, artist: v.artiest), (l) => l.isEmpty);
      final alle = MusicBrainzService.rangschikGroepen(l, single: false, titel: titel);
      if (alle.isEmpty) continue;
      int rang(MbReleaseGroup g) => MusicBrainzService.titelRang(g.title, titel);
      final beste = rang(alle.first);
      final namen = [
        alle.first,
        if (beste < 2)
          for (final g in alle.skip(1))
            if (rang(g) == beste && g.primaryType == alle.first.primaryType) g,
      ];
      return [
        for (final g in namen.take(_zelfdeNaam))
          (id: g.mbid, zeker: namen.length == 1 && zelfdePlaatTitel(v.album, g.title)),
      ];
    }
    return const [];
  }

  /// Een uitgave als bestand met één afbeelding heeft alleen een hoes. Meer dan vier keer vragen is het niet waard: van 59 albums
  /// had er één zo'n boekje (01-01-2027).
  static const _minsteDigitaal = 2, _digitaleUitgaven = 4;

  @override
  Future<List<DigitaalBoekje>> digitaal(BoekjeVraag v) async {
    final (:eigen, :jouw) = await _eigen(v);
    final groep = jouw ? eigen?.releaseGroupId ?? '' : '';
    final groepen = [
      if (groep.isNotEmpty) groep else
        for (final g in await _opTitel(v))
          if (g.zeker || v.hoes != null) g.id,
    ];
    final alle = [
      for (final g in groepen)
        ...zonderJapansePersingen(await _of('persingen', () => mb.editionsOf(g), (l) => l.isEmpty), (r) => r.country),
    ];
    final kans = [
      for (final r in alle)
        if (r.format.toLowerCase().contains('digital media') && (r.scanStand?.aantal ?? 0) >= _minsteDigitaal) r,
    ]..sort((a, b) => b.scanStand!.aantal.compareTo(a.scanStand!.aantal));
    final uit = <DigitaalBoekje>[];
    for (final r in kans.take(_digitaleUitgaven)) {
      final l = await _of('scans', () => mb.art(r.mbid), (l) => l.isEmpty);
      final boek = l.where((i) => _isPdf(i) && i.types.any((t) => t.toLowerCase() == 'booklet')).firstOrNull;
      if (boek == null) continue;
      uit.add((id: r.mbid, pdf: boek.url, voor: l.where((i) => i.isFront && !_isPdf(i)).firstOrNull?.thumb ?? ''));
    }
    return uit;
  }

  static bool _isPdf(MbImage i) => i.url.toLowerCase().endsWith('.pdf');

  @override
  Future<List<ScanAdres>> scans(String persing) async => [
        for (final i in await _of('scans', () => mb.art(persing), (l) => l.isEmpty))
          if (!_isPdf(i)) (klein: i.thumb, gewoon: i.full, vol: i.url, soort: soortVan(i)),
      ];

  @override
  Future<({String id, List<ScanAdres> scans, bool jouw})?> discogs(BoekjeVraag v) async {
    final d = discogsDienst();
    if (!d.available) return null;
    final voor = DiscogsService.transportErrors;
    final u = await d.edition(v.artiest, v.album, expectedTracks: v.nummers, pinned: v.discogs);
    if (u == null) return DiscogsService.transportErrors != voor ? throw const BoekjeStoring('discogs') : null;
    final scans = await _scansVan(d, u);
    return scans.isEmpty ? null : (id: '${u.releaseId}', scans: scans, jouw: isJouwUitgave(v, u));
  }

  @override
  Future<List<String>> discogsAndere(BoekjeVraag v, String? niet) async {
    final d = discogsDienst();
    if (!d.available) return const [];
    final voor = DiscogsService.transportErrors;
    final l = await d.andereCds(v.artiest, v.album, niet: int.tryParse(niet ?? ''));
    if (l.isEmpty && DiscogsService.transportErrors != voor) throw const BoekjeStoring('discogs');
    return [for (final id in l) '$id'];
  }

  @override
  Future<List<ScanAdres>> discogsScans(String id) async {
    final d = discogsDienst(), nr = int.tryParse(id);
    if (!d.available || nr == null) return const [];
    final u = await d.release(nr);
    if (u == null) throw const BoekjeStoring('discogs');
    return _scansVan(d, u);
  }

  /// De afbeeldingen van een uitgave, met wat elk ervan is. Leeg als er geen boekje bij kan zijn.
  Future<List<ScanAdres>> _scansVan(DiscogsService d, DiscogsEdition u) async {
    if (!isCd(u.format) || u.images.length < 4) return const [];
    final kopieen = <Uint8List?>[];
    for (final i in u.images) {
      final b = await d.fetchImage(i.thumb);
      if (b != null) _klein[i.thumb] = b;
      kopieen.add(b);
    }
    if (kopieen.every((b) => b == null)) throw const BoekjeStoring('discogs');
    final verhouding = [for (final i in u.images) i.height == 0 ? 0.0 : i.width / i.height];
    final rol = await rollenBuitenDeTekendraad([for (final i in u.images) i.primary], verhouding, kopieen);
    return [
      for (final (n, i) in u.images.indexed)
        (
          klein: i.thumb,
          gewoon: i.uri,
          vol: i.uri,
          soort: n == rol.front
              ? ScanSoort.voor
              : n == rol.disc
                  ? ScanSoort.cd
                  : n == rol.back
                      ? ScanSoort.achter
                      // Een bladzijde is vierkant; de achterkant van het doosje is 1,28 en de lade eronder 1,2.
                      : (verhouding[n] - 1).abs() < .08 && i.width >= 500
                          ? ScanSoort.boekje
                          : ScanSoort.anders
        ),
    ];
  }

  @override
  Future<List<Inscan>> inscans(BoekjeVraag v) => _inscans.zoek(v.artiest, v.album);

  @override
  Future<List<ScanAdres>> inscan(String id) => _inscans.scans(id);

  @override
  Future<({int w, int h})?> maat(String url) async {
    if (url.contains('/iiif/')) return _inscans.maat(url);
    if (scanBronVan(url) != ScanBron.discogs) return mb.maatVan(url);
    final b = await discogsDienst().fetchImage(url);
    return b == null ? null : imageSize(b);
  }

  @override
  Future<Uint8List?> haal(String url) async {
    final al = _klein.remove(url);
    if (al != null) return al;
    if (scanBronVan(url) == ScanBron.discogs) return discogsDienst().fetchImage(url);
    final r = await mb.haalScan(url);
    if (r.storing) throw BoekjeStoring(url);
    return r.data;
  }

  static String kaal(String? s) => (s ?? '').replaceAll(RegExp('[^0-9a-zA-Z]'), '').toLowerCase();

  /// Cd, ook als sacd, hdcd of "enhanced". Geen lp, geen bestand.
  static bool isCd(String formaat) => RegExp(r'\b(CD|HDCD|SACD|SHM-CD|CD-R|Hybrid SACD)\b', caseSensitive: false).hasMatch(formaat);

  static List<Persing> rangschik(List<Persing> l) =>
      [...l]..sort((a, b) => a.eigen != b.eigen ? (a.eigen ? -1 : 1) : b.aantal.compareTo(a.aantal));

  static ScanSoort soortVan(MbImage i) {
    final t = {for (final x in i.types) x.toLowerCase()};
    if (i.isFront) return ScanSoort.voor;
    if (t.contains('booklet') && !t.contains('tray') && !t.contains('medium')) return ScanSoort.boekje;
    if (i.isBack) return ScanSoort.achter;
    return i.isDisc ? ScanSoort.cd : ScanSoort.anders;
  }
}
