/// De gekozen artiestfoto ophalen om te tekenen ("Foto kiezen", 19-12-2026).
///
/// De volgorde: geheugen, schijf, de pc (in de maat van dit scherm), en pas daarna het web. Vroeger haalde elk scherm de
/// foto bij elk bezoek opnieuw van de site, en was hij weg als de site weg was.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'artiestfoto.dart';
import 'artiestfoto_kast.dart';
import 'lan/client.dart' show RemoteClient;

/// Hoe groot een foto voor een rondje of een kaart is, en voor een kop: [pc] tekent van de schijf, een tv is 1920 breed, en
/// een gsm of iPad heeft aan 2560 genoeg (de kop decodeert tot die breedte).
const int kPortretLang = 512;
int kopFotoLang({required bool tv, required bool pc}) => tv ? 1920 : (pc ? 3840 : 2560);

class ArtiestFotoHaler {
  ArtiestFotoHaler({
    FotoKast? Function()? kast,
    RemoteClient? Function()? pc,
    String Function()? map,
  })  : _kast = kast ?? (() => null),
        _pc = pc ?? (() => null),
        _map = map ?? (() => '');

  final FotoKast? Function() _kast;
  final RemoteClient? Function() _pc;
  final String Function() _map;

  final _geheugen = <String, Uint8List>{};
  final _bezig = <String, Future<Uint8List?>>{};
  int _bytes = 0;

  /// Zo'n honderd portretten en een tiental koppen.
  static const int kGeheugenHoogstens = 24 * 1024 * 1024;

  String _sleutel(String adres, int lang) => '${fotoHash(adres)}_${fotoTrede(lang)}';

  /// De foto als hij er al is, voor het eerste beeld. Altijd hetzelfde object: een `Image.memory` herkent een beeld daaraan,
  /// en wat de app over de gezichten weet ook (`bekendeBlik`).
  Uint8List? inGeheugen(String adres, {required int lang}) {
    final s = _sleutel(adres, lang);
    final b = _geheugen.remove(s);
    if (b != null) _geheugen[s] = b;
    return b;
  }

  void _onthoud(String s, Uint8List b) {
    final oud = _geheugen.remove(s);
    if (oud != null) _bytes -= oud.length;
    _geheugen[s] = b;
    _bytes += b.length;
    while (_bytes > kGeheugenHoogstens && _geheugen.length > 1) {
      _bytes -= _geheugen.remove(_geheugen.keys.first)!.length;
    }
  }

  /// De foto op [adres] met een langste zijde van ongeveer [lang]; null als niemand hem heeft.
  Future<Uint8List?> haal(String adres, {required int lang}) {
    final al = inGeheugen(adres, lang: lang);
    if (al != null) return Future.value(al);
    final s = _sleutel(adres, lang);
    return _bezig[s] ??= _haal(adres, s, lang).then((b) {
      if (b != null) _onthoud(s, b);
      return b;
    }).whenComplete(() {
      _bezig.remove(s);
    });
  }

  Future<Uint8List?> _haal(String adres, String s, int lang) async {
    final kast = _kast();
    if (kast != null) {
      return await kast.haal(adres) == null ? null : await kast.opMaat(fotoHash(adres), lang);
    }
    final map = _map();
    final f = map.isEmpty ? null : File('$map${Platform.pathSeparator}$s.jpg');
    if (f != null) {
      try {
        final b = await f.readAsBytes();
        if (b.length > 100) return b;
      } catch (_) {/* ligt hier nog niet */}
    }
    final b = await _pc()?.artiestFoto(fotoHash(adres), lang: lang);
    if (b != null && waaromGeenFoto(b) == null) {
      if (f != null) {
        try {
          await f.parent.create(recursive: true);
          await f.writeAsBytes(b);
        } catch (_) {/* een volle schijf mag je de foto niet kosten */}
      }
      return b;
    }
    if (isEigenFoto(adres)) return null;
    return FotoKast.vanWeb(adres);
  }
}

/// De haler van deze app; `main` geeft hem de pc of de kast.
ArtiestFotoHaler artiestFotoHaler = ArtiestFotoHaler();

/// Eén keer alles wat al gekozen was naar de kast halen, rustig na elkaar: daarna mag een site verdwijnen. Geeft terug hoeveel
/// er bij kwamen en hoeveel er niet meer te krijgen zijn.
Future<({int nieuw, int weg})> vulFotoKast(FotoKast kast, Iterable<String> adressen,
    {Duration pauze = const Duration(seconds: 2)}) async {
  var nieuw = 0, weg = 0;
  for (final a in adressen.toSet()) {
    if (isEigenFoto(a) || await kast.heeft(fotoHash(a))) continue;
    await kast.haal(a) == null ? weg++ : nieuw++;
    await Future<void>.delayed(pauze);
  }
  return (nieuw: nieuw, weg: weg);
}
