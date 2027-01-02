/// Cd's die iemand helemaal ingescand heeft: een map per cd op het Internet Archive, met een bestand per bladzijde van zo'n 5600
/// punten hoog.
///
/// Het archief met hoezen had van "Can't Take Me Home" van P!nk een boekje van 150 punten hoog: strepen in plaats van letters
/// (Saber, 02-01-2027). Van de 4359 mappen hoorden er 123 bij een album van Saber, en bij 29 daarvan was er nog geen boekje.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../organize.dart' show normKey;
import '../release_format.dart' show isJapansePersing;
import '../zelfde_plaat.dart';
import 'boekje.dart';
import 'maker.dart';
import 'paren.dart';

typedef _Cd = ({String id, String artiest, String titel});

class Inscans {
  Inscans({required this.haal, required this.plek, DateTime Function()? nu}) : _nu = nu ?? DateTime.now;

  /// Null als het er niet is. Gooit [BoekjeStoring] als er geen antwoord komt.
  final Future<Uint8List?> Function(String url) haal;

  /// Waar de lijst bewaard wordt.
  final File Function() plek;
  final DateTime Function() _nu;

  /// Eén vraag geeft ze allemaal: 1 MB. Dat is beleefder dan bij elk album zoeken, en een album opzoeken kost dan niets.
  static final lijstAdres = Uri.https('archive.org', '/services/search/v1/scrape', {
    'q': 'mediatype:image AND subject:cd AND subject:scan',
    'fields': 'identifier,title',
    'count': '10000',
  }).toString();

  static const _blijft = Duration(days: 30), _naStoring = Duration(minutes: 10);

  /// De mappen per manier om de titel te schrijven.
  Map<String, List<_Cd>>? _lijst;
  DateTime? _tot, _stil;
  Future<Map<String, List<_Cd>>>? _bezig;

  /// De mappen die deze plaat kunnen zijn, wat het zekerst is eerst.
  Future<List<Inscan>> zoek(String artiest, String album) async {
    final l = await (_bezig ??= _haalLijst().whenComplete(() => _bezig = null));
    final mijn = _kaal(artiest);
    final uit = <Inscan>[
      for (final c in {for (final v in plaatVormen(album)) ...?l[v]})
        if (zelfdePlaatTitel(album, c.titel) && zelfdePlaatArtiest(artiest, album, c.artiest))
          (id: c.id, zeker: _kaal(c.artiest) == mijn),
    ];
    return [...uit.where((i) => i.zeker), ...uit.where((i) => !i.zeker)];
  }

  /// "Nirvana (2)" is bij Discogs de tweede met die naam.
  static String _kaal(String artiest) =>
      normKey(artiest.replaceFirst(RegExp(r'\s*\(\d+\)$'), '')).replaceFirst(RegExp('^the '), '');

  Future<Map<String, List<_Cd>>> _haalLijst() async {
    final nu = _nu(), al = _lijst;
    if (al != null && nu.isBefore(_tot!)) return al;
    if (al == null && _stil != null && nu.difference(_stil!) < _naStoring) throw const BoekjeStoring('inscans');
    final f = plek();
    final staat = await f.exists();
    if (staat && nu.difference(await f.lastModified()) < _blijft) {
      final l = await _lees(await f.readAsBytes());
      if (l.isNotEmpty) return _zet(l, (await f.lastModified()).add(_blijft));
    }
    Map<String, List<_Cd>> vers = const {};
    try {
      final b = await haal(lijstAdres);
      if (b != null) vers = await _lees(b);
      if (vers.isNotEmpty) await _bewaar(f, b!);
    } on BoekjeStoring {
      // Dan de oude lijst, als die er is.
    }
    if (vers.isNotEmpty) return _zet(vers, nu.add(_blijft));
    final oud = al ?? (staat ? await _lees(await f.readAsBytes()) : const <String, List<_Cd>>{});
    if (oud.isNotEmpty) return _zet(oud, nu.add(_naStoring));
    _stil = nu;
    throw const BoekjeStoring('inscans');
  }

  Map<String, List<_Cd>> _zet(Map<String, List<_Cd>> l, DateTime tot) {
    _tot = tot;
    return _lijst = l;
  }

  static Future<void> _bewaar(File f, Uint8List b) async {
    try {
      final deel = File('${f.path}.deel');
      await deel.writeAsBytes(b);
      await deel.rename(f.path);
    } on FileSystemException {
      // Niet kunnen bewaren kost de volgende keer een vraag.
    }
  }

  /// Leeg als dit geen lijst is.
  static Future<Map<String, List<_Cd>>> _lees(Uint8List b) => Isolate.run(() {
        final uit = <String, List<_Cd>>{};
        try {
          for (final m in (jsonDecode(utf8.decode(b)) as Map)['items'] as List) {
            final c = _cd('${(m as Map)['identifier']}', '${m['title']}');
            if (c == null) continue;
            for (final v in plaatVormen(c.titel)) {
              (uit[v] ??= []).add(c);
            }
          }
        } catch (_) {
          return const {};
        }
        return uit;
      });

  /// "P!NK – Can't Take Me Home (CD, Album, Canada)". Het boekje van een single is een ander, en Japans kun je niet lezen.
  static _Cd? _cd(String id, String titel) {
    final m = RegExp(r'^(.+?) – (.+) \(([^()]*)\)$').firstMatch(titel.trim());
    if (m == null) return null;
    final soort = [for (final x in m[3]!.split(',')) x.trim().toLowerCase()];
    final cd = RegExp(r'^(\d+x)?(cdr?|hdcd|sacd)$').hasMatch(soort.first);
    if (!cd || soort.contains('single') || soort.contains('maxi-single') || isJapansePersing(soort.last)) return null;
    return (id: id, artiest: m[1]!, titel: m[2]!);
  }

  /// De scans in een map, op volgorde. Leeg als de map er niet meer is.
  Future<List<ScanAdres>> scans(String id) async {
    final b = await haal('https://archive.org/metadata/$id/files');
    if (b == null) return const [];
    final namen = <String>[];
    try {
      for (final f in (jsonDecode(utf8.decode(b)) as Map)['result'] as List? ?? const []) {
        final n = '${(f as Map)['name']}';
        if (f['source'] == 'original' && !n.startsWith('__ia') && _beeld.hasMatch(n)) namen.add(n);
      }
    } on FormatException {
      return const [];
    }
    namen.sort(_opNummer);
    var voor = namen.any(_isVoor);
    return [
      for (final n in namen)
        (
          klein: _adres(id, n, '!500,500'),
          gewoon: _adres(id, n, '!1400,1400'),
          vol: _adres(id, n, '!${2 * kBesteHoogte},$kBesteHoogte'),
          soort: _isVoor(n)
              ? ScanSoort.voor
              : n.toLowerCase().contains('booklet')
                  ? (voor ? ScanSoort.boekje : () {
                      voor = true;
                      return ScanSoort.voor;
                    }())
                  : _schijf.hasMatch(n)
                      ? ScanSoort.cd
                      : _achter.hasMatch(n)
                          ? ScanSoort.achter
                          : ScanSoort.anders,
        ),
    ];
  }

  /// Hoe groot de scan op dit adres in het echt is. Null als het geen adres van hier is, of als het niet te zien is.
  Future<({int w, int h})?> maat(String url) async {
    final m = RegExp(r'^(https://iiif\.archive\.org/image/iiif/3/[^/]+)/full/').firstMatch(url);
    final b = m == null ? null : await haal('${m[1]}/info.json');
    if (b == null) return null;
    try {
      final j = jsonDecode(utf8.decode(b)) as Map;
      return (w: (j['width'] as num).toInt(), h: (j['height'] as num).toInt());
    } catch (_) {
      return null;
    }
  }

  static final _beeld = RegExp(r'\.(jpe?g|png|tiff?|jp2|webp)$', caseSensitive: false);
  static final _schijf = RegExp(r'\b(cdr?|dvd|disc|matrix)\d*\b', caseSensitive: false);
  static final _achter = RegExp(r'\b(back|tray|inlay|spine)\b', caseSensitive: false);
  static bool _isVoor(String n) => RegExp(r'\bfront\b', caseSensitive: false).hasMatch(n);

  /// De beeldserver van het archief verkleint zelf: het bestand is 30 MB.
  static String _adres(String id, String naam, String maat) =>
      'https://iiif.archive.org/image/iiif/3/$id%2F${Uri.encodeComponent(naam)}/full/$maat/0/default.jpg';

  static int _opNummer(String a, String b) {
    List<int> nrs(String s) => [for (final m in RegExp(r'\d+').allMatches(s)) int.tryParse(m[0]!) ?? 0];
    final x = nrs(a), y = nrs(b);
    for (var i = 0; i < x.length && i < y.length; i++) {
      if (x[i] != y[i]) return x[i].compareTo(y[i]);
    }
    return x.length != y.length ? x.length.compareTo(y.length) : a.compareTo(b);
  }
}
