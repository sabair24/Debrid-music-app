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
import 'lan/client.dart' show RemoteClient, RemoteException;
import 'library.dart';

/// Hoe groot een foto voor een rondje of een kaart is, en voor een kop. Een tv is 1920 breed; elk ander scherm krijgt hem tot
/// 3840: de staande kop van een gsm is 1960 hoog, en een liggende foto die dat vult is er 3500 breed. Zie `decodeerBreedte`.
const int kPortretLang = 512;
int kopFotoLang({required bool tv}) => tv ? 1920 : 3840;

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

  /// Het origineel van een foto die je bekijkt maar nog niet koos. Op de pc blijft er dan niets van liggen.
  Future<Uint8List?> origineel(String adres) async {
    final hash = fotoHash(adres);
    final kast = _kast();
    final al = kast != null ? await kast.lees(hash) : await _pc()?.artiestFoto(hash, lang: kFotoTrap.last);
    if (al != null && waaromGeenFoto(al) == null) return al;
    return isEigenFoto(adres) ? null : FotoKast.vanWeb(adres);
  }

  /// Een foto die hier al in het geheugen zit, klaarleggen voor de kop en de rondjes: dan staat hij er meteen na Bewaar.
  void leg(String adres, Uint8List bytes, {required int kop}) {
    _onthoud(_sleutel(adres, kop), bytes);
    _onthoud(_sleutel(adres, kPortretLang), bytes);
  }

  Future<Uint8List?> _haal(String adres, String s, int lang) async {
    final kast = _kast();
    if (kast != null) {
      final hash = fotoHash(adres);
      return await kast.opMaat(hash, lang) ?? (await kast.haal(adres) == null ? null : await kast.opMaat(hash, lang));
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
          // Eerst ernaast: een app die halverwege gesloten wordt, houdt anders voor altijd een halve foto.
          final naast = File('${f.path}.deel');
          await naast.writeAsBytes(b);
          await naast.rename(f.path);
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

/// Bewaar [bytes] als de foto van [artiest]: eerst het origineel naar de pc, dan pas de keuze. Elk toestel dat de keuze hoort,
/// kan de foto dan meteen bij de pc halen. Gooit een leesbare fout als het niet lukt.
Future<void> bewaarArtiestFoto(LibraryStore lib, String artiest, String adres, Uint8List bytes,
    {Fotoplek plek = Fotoplek.alle, Map<String, String> koppen = const {}, required int kop}) async {
  final hash = fotoHash(adres);
  try {
    final client = lib.remote;
    if (lib.isRemote) {
      if (client == null) throw const RemoteException('De pc is niet bereikbaar.');
      await client.stuurArtiestFoto(hash, bytes);
    } else if (await lib.fotoKast().bewaar(hash, bytes) case final nee?) {
      throw RemoteException(nee);
    }
  } on RemoteException {
    // Van een site kan de pc hem ook zelf halen. Een eigen foto staat alleen hier: zonder pc is er niets bewaard.
    if (isEigenFoto(adres)) rethrow;
  }
  artiestFotoHaler.leg(adres, bytes, kop: kop);
  await lib.zetArtiestVak(artiest, metFoto(lib.artiestVak(artiest), adres, plek: plek, koppen: koppen));
}
