/// De artiestfoto's die Saber koos, in volle grootte op de pc ("Foto kiezen", 19-12-2026).
///
/// **Waarom.** Een keuze was alleen een webadres, en elk toestel haalde de foto zelf op. Verdwijnt de site, dan is de foto
/// weg (gemeten op 19-12-2026: die van Fergie gaf 404 en die van Wham 429). Nu staat het origineel hier, op de hash van zijn
/// adres, en vraagt een toestel hem aan de pc in de maat van zijn scherm.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'artiestfoto.dart';
import 'artwork.dart' show verkleindeFotoBuitenDeTekendraad;
import 'beeldmaat.dart' show imageSize;

/// Groter dan dit is geen foto voor een scherm, en de pc laadt hem niet in zijn geheugen.
const int kFotoHoogstensBytes = 24 * 1024 * 1024, kFotoHoogstensPixels = 12000;

/// De maten waarin de pc een foto uitdeelt (langste zijde). Een vaste trap, zodat tien toestellen niet tien versies maken.
const List<int> kFotoTrap = [512, 1280, 1920, 2560, 3840];
int fotoTrede(int lang) => kFotoTrap.firstWhere((t) => t >= lang, orElse: () => kFotoTrap.last);

/// Waarom [b] geen bruikbare foto is, in gewone taal, of null als hij goed is. Een site die een pagina teruggeeft in plaats
/// van een foto, valt hier af.
String? waaromGeenFoto(Uint8List b) {
  if (b.length > kFotoHoogstensBytes) return 'Deze foto is te zwaar (meer dan 24 MB).';
  final avif = b.length > 12 && String.fromCharCodes(b, 4, 8) == 'ftyp';
  if (avif) return 'Deze foto is een AVIF- of HEIC-bestand, en dat kan niet elk toestel tonen.';
  final maat = b.length < 100 ? null : imageSize(b);
  if (maat == null) return 'Daar staat geen foto die de app kan lezen.';
  if (maat.w > kFotoHoogstensPixels || maat.h > kFotoHoogstensPixels) return 'Deze foto is te groot (${maat.w} × ${maat.h}).';
  if (maat.w < 50 || maat.h < 50) return 'Dat is een miniatuur, geen foto.';
  return null;
}

/// Mag de pc dit adres voor een foto ophalen? Alleen het internet, ook na een doorverwijzing: een adres op het eigen netwerk
/// (de modem, een speaker) of op deze pc hoort hier niet.
bool fotoAdresMag(Uri u) {
  if ((u.scheme != 'https' && u.scheme != 'http') || u.userInfo.isNotEmpty) return false;
  final host = u.host.toLowerCase();
  final ip = InternetAddress.tryParse(host);
  if (ip != null) return _opHetInternet(ip);
  const binnen = ['.localhost', '.local', '.lan', '.home', '.internal', '.localdomain', '.home.arpa', '.invalid'];
  return host.contains('.') && !binnen.any(host.endsWith);
}

bool _opHetInternet(InternetAddress ip) {
  if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) return false;
  var r = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv6) {
    // ::ffff:192.168.0.1 is gewoon 192.168.0.1.
    final v4 = r.take(10).every((x) => x == 0) && r[10] == 0xff && r[11] == 0xff;
    if (!v4) return (r[0] & 0xfe) != 0xfc && r.any((x) => x != 0);
    r = r.sublist(12);
  }
  return !(r[0] == 0 || r[0] == 10 || r[0] == 127 || (r[0] == 169 && r[1] == 254) ||
      (r[0] == 172 && r[1] >= 16 && r[1] < 32) || (r[0] == 192 && r[1] == 168) ||
      (r[0] == 100 && r[1] >= 64 && r[1] < 128) || r[0] >= 224);
}

/// Waar een naam naar wijst. Een gewone naam (`iets.nip.io`) of een half getal (`127.1`) kan even goed de modem zijn als
/// `192.168.0.1` zelf: [fotoAdresMag] ziet alleen de tekst.
typedef ZoekOp = Future<List<InternetAddress>> Function(String naam);

Future<bool> _wijstNaarInternet(Uri u, ZoekOp zoekOp) async {
  final waar = await zoekOp(u.host).timeout(const Duration(seconds: 8));
  return waar.isNotEmpty && waar.every(_opHetInternet);
}

/// Hoe lang we wachten als een site zegt dat het te druk is, voor we het opnieuw vragen.
const kWeigerWacht = [Duration(milliseconds: 1500), Duration(seconds: 4), Duration(seconds: 8)];

/// Wie er vraagt. Wikimedia weigert een naamloze vrager eerder: gemeten op 19-12-2026, dezelfde reeks foto's om en om gevraagd,
/// kreeg een gewone Dart-app na 13 foto's "429 Too Many Requests" en deze naam pas na 20.
const kFotoKenmerk = 'DebridMusic/1.0 ( https://github.com/sabair24/Debrid-music-app )';

/// Een foto van het web, met hoogstens [kFotoHoogstensBytes] en [stappen] doorverwijzingen. Null als het niet lukt.
/// [van] is de pagina waar hij op stond: veel sites geven een foto alleen aan wie van hun eigen pagina komt.
/// Is het daar te druk (429 of 503), dan wachten we zoals in [opnieuw] en vragen we het nog eens.
Future<Uint8List?> haalFotoVanWeb(String adres,
    {http.Client? client,
    ZoekOp? zoekOp,
    String? van,
    String? kenmerk,
    int stappen = 5,
    List<Duration> opnieuw = kWeigerWacht}) async {
  final c = client ?? http.Client();
  final wijs = zoekOp ?? (client == null ? InternetAddress.lookup : null);
  try {
    var u = Uri.tryParse(adres);
    var poging = 0;
    for (var i = 0; i <= stappen && u != null; i++) {
      if (!fotoAdresMag(u) || (wijs != null && !await _wijstNaarInternet(u, wijs))) return null;
      final req = http.Request('GET', u)
        ..followRedirects = false
        ..headers['User-Agent'] = kenmerk ?? kFotoKenmerk
        ..headers['Accept'] = 'image/jpeg,image/png,image/webp,image/*;q=0.8';
      if (van != null) req.headers['Referer'] = van;
      final res = await c.send(req).timeout(const Duration(seconds: 12));
      if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
        final naar = res.headers['location'];
        unawaited(res.stream.drain<void>().catchError((Object _) {}));
        u = naar == null ? null : u.resolve(naar);
        continue;
      }
      if ((res.statusCode == 429 || res.statusCode == 503) && poging < opnieuw.length) {
        unawaited(res.stream.drain<void>().catchError((Object _) {}));
        final gevraagd = int.tryParse(res.headers['retry-after'] ?? '') ?? 0;
        // Langer dan tien seconden wacht niemand op een foto; dan liever nog een keer voor niets gevraagd.
        final eigen = opnieuw[poging++];
        final wacht = Duration(seconds: gevraagd.clamp(0, 10));
        await Future<void>.delayed(wacht > eigen ? wacht : eigen);
        i--; // dit was geen doorverwijzing
        continue;
      }
      if (res.statusCode != 200) return null;
      final uit = BytesBuilder(copy: false);
      await for (final stuk in res.stream.timeout(const Duration(seconds: 12))) {
        uit.add(stuk);
        if (uit.length > kFotoHoogstensBytes) return null;
      }
      final b = uit.takeBytes();
      return waaromGeenFoto(b) == null ? b : null;
    }
  } catch (_) {/* geen net, geen site: geen foto */} finally {
    if (client == null) c.close();
  }
  return null;
}

/// [haalFotoVanWeb] in een eigen isolate, voor als je er op een scherm op wacht. Een beveiligde verbinding komt in brokjes van
/// enkele kB binnen, en elk brokje wacht zijn beurt af tussen twee beelden: met het wieltje boven het webvenster duurde een
/// foto van 600 kB op een traag toestel 12 s in plaats van 1,5 (gemeten op 19-12-2026).
Future<Uint8List?> haalFotoNaastHetScherm(String adres, {String? van, String? kenmerk}) =>
    Isolate.run(() => haalFotoVanWeb(adres, van: van, kenmerk: kenmerk));

class FotoKast {
  FotoKast(this._map, {Future<Uint8List?> Function(String adres)? haalWeb})
      : _haalWeb = haalWeb ?? ((a) => vanWeb(a));

  /// Hoe een kast een foto van het web haalt; een toets zet hier iets anders, anders vraagt ze het echte internet.
  static Future<Uint8List?> Function(String adres) vanWeb = haalFotoVanWeb;

  final String Function() _map;
  final Future<Uint8List?> Function(String adres) _haalWeb;
  final _bezig = <String, Future<Uint8List?>>{};

  static final _hash = RegExp(r'^[0-9a-f]{40}$');
  static bool geldigeHash(String h) => _hash.hasMatch(h);

  File _bestand(String hash, [int? trede]) =>
      File('${_map()}${Platform.pathSeparator}$hash${trede == null ? '' : '_$trede'}.jpg');

  Future<Uint8List?> _leesBestand(File f) async {
    try {
      final b = await f.readAsBytes();
      return b.length < 100 ? null : b;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> lees(String hash) async => geldigeHash(hash) ? _leesBestand(_bestand(hash)) : null;
  Future<bool> heeft(String hash) async => geldigeHash(hash) && await _bestand(hash).exists();

  /// Hoe groot het origineel is, of null als het hier niet ligt. Alleen het begin van het bestand: daar staat de maat.
  Future<({int w, int h})?> maat(String hash) async {
    if (!geldigeHash(hash)) return null;
    if (_maten[hash] case final m?) return m;
    RandomAccessFile? f;
    try {
      f = await _bestand(hash).open();
      final m = imageSize(await f.read(512 * 1024));
      if (m != null) _maten[hash] = m;
      return m;
    } catch (_) {
      return null;
    } finally {
      await f?.close();
    }
  }

  final _maten = <String, ({int w, int h})>{};

  /// Bewaar [b] onder [hash]. Wat er al ligt, blijft liggen: dezelfde sleutel is dezelfde foto. Null als het goed is, en
  /// anders waarom niet.
  Future<String?> bewaar(String hash, Uint8List b) async {
    if (!geldigeHash(hash)) return 'Ongeldige foto.';
    final nee = waaromGeenFoto(b);
    if (nee != null) return nee;
    if (await heeft(hash)) return null;
    return await _schrijf(_bestand(hash), b) ? null : 'De pc kon de foto niet bewaren.';
  }

  Future<bool> _schrijf(File f, Uint8List b) async {
    try {
      await f.parent.create(recursive: true);
      // Eerst ernaast en dan hernoemen: een afgebroken schrijfbeurt laat geen halve foto achter.
      final tijdelijk = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.deel');
      await tijdelijk.writeAsBytes(b);
      await tijdelijk.rename(f.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Het origineel van [adres]: uit de kast, en anders van het web (en dan meteen bewaard). Twee vragers delen één keer halen.
  Future<Uint8List?> haal(String adres) {
    final hash = fotoHash(adres);
    return _bezig[hash] ??= () async {
      final al = await lees(hash);
      if (al != null || isEigenFoto(adres)) return al;
      final b = await _haalWeb(adres);
      if (b == null || await bewaar(hash, b) != null) return null;
      return b;
    }()
        .whenComplete(() {
      _bezig.remove(hash);
    });
  }

  /// De foto [hash] met een langste zijde van hoogstens [lang] (omhoog afgerond op [kFotoTrap]); het origineel als dat niet
  /// groter is.
  Future<Uint8List?> opMaat(String hash, int lang) async {
    if (!geldigeHash(hash)) return null;
    final trede = fotoTrede(lang);
    // Eerst de kleine: een origineel is tot 24 MB, en door de artiesten schuiven vraagt er tweehonderd.
    final al = await _leesBestand(_bestand(hash, trede));
    if (al != null) return al;
    final bron = await lees(hash);
    if (bron == null) return null;
    final maat = imageSize(bron);
    if (maat == null || (maat.w <= trede && maat.h <= trede)) return bron;
    final sleutel = '$hash|$trede';
    return _bezig[sleutel] ??= () async {
      final klein = await verkleindeFotoBuitenDeTekendraad(bron, trede);
      if (klein == null) return bron;
      await _schrijf(_bestand(hash, trede), klein);
      return klein;
    }()
        .whenComplete(() {
      _bezig.remove(sleutel);
    });
  }
}
