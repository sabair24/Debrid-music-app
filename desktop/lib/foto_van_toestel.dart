/// Een eigen foto voor een artiest: uit de fotogalerij (gsm, iPad), van de schijf of gesleept (pc, Mac).
///
/// Saber koos op 19-12-2026 "uit je fotogalerij + bestand of slepen". Zo'n foto staat nergens op internet, dus de pc bewaart hem en
/// deelt hem uit; het adres is verzonnen en hangt aan de inhoud (`eigenFotoAdres`).
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' show sha1;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'artiestfoto.dart';
import 'artiestfoto_kast.dart';
import 'artwork.dart' show verkleindeFotoBuitenDeTekendraad;
import 'beeldmaat.dart' show imageSize;

/// Waarom een bestand niet gaat, in gewone taal.
class FotoFout implements Exception {
  const FotoFout(this.uitleg);
  final String uitleg;
  @override
  String toString() => uitleg;
}

bool get opTelefoonOfTablet => Platform.isAndroid || Platform.isIOS;

/// De kiezer van het toestel zelf. De app krijgt alleen de foto die je aantikt. Null als je niets koos.
Future<GevondenFoto?> fotoVanToestel() async {
  // Op een telefoon maakt de kiezer er meteen een JPEG van die elk toestel kan tonen: een iPhone bewaart foto's als HEIC.
  final zijde = kFotoTrap.last.toDouble();
  final f = await ImagePicker().pickImage(
      source: ImageSource.gallery, maxWidth: zijde, maxHeight: zijde, imageQuality: 92, requestFullMetadata: false);
  return f == null ? null : maakEigenFoto(await f.readAsBytes());
}

/// Maak van [ruw] een foto voor de kast: rechtop, hoogstens zo groot als een scherm nodig heeft, en zonder de plaats waar hij
/// genomen is. Gooit [FotoFout] als het geen foto is.
Future<GevondenFoto> maakEigenFoto(Uint8List ruw) async {
  if (ruw.length > 80 * 1024 * 1024) throw const FotoFout('Dit bestand is te groot voor een foto (meer dan 80 MB).');
  final jpeg = ruw.length > 2 && ruw[0] == 0xFF && ruw[1] == 0xD8;
  // Een PNG of WebP van een gewone maat blijft zoals hij is: daar zit geen draaiing in, wel soms een doorzichtige achtergrond.
  var b = !jpeg && waaromGeenFoto(ruw) == null && _past(ruw) ? ruw : null;
  b ??= await verkleindeFotoBuitenDeTekendraad(ruw, kFotoTrap.last) ?? await _metHetToestel(ruw);
  if (b == null) throw const FotoFout('Dit is geen foto die de app kan lezen. Kies een JPG of PNG.');
  if (waaromGeenFoto(b) case final nee?) throw FotoFout(nee);
  return (adres: eigenFotoAdres(sha1.convert(b).toString()), bytes: b);
}

bool _past(Uint8List b) {
  final m = imageSize(b);
  return m != null && m.w <= kFotoTrap.last && m.h <= kFotoTrap.last;
}

/// Wat het pakket `image` niet kent (HEIC van een iPhone), kan een Mac of iPad zelf wel lezen. Windows niet.
Future<Uint8List?> _metHetToestel(Uint8List ruw) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(ruw);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final lang = w > h ? w : h;
      if (lang <= kFotoTrap.last) return const ui.TargetImageSize();
      return w > h ? ui.TargetImageSize(width: kFotoTrap.last) : ui.TargetImageSize(height: kFotoTrap.last);
    });
    final beeld = (await codec.getNextFrame()).image;
    final w = beeld.width, h = beeld.height;
    final rgba = (await beeld.toByteData(format: ui.ImageByteFormat.rawRgba))?.buffer;
    beeld.dispose();
    codec.dispose();
    if (rgba == null) return null;
    return await Isolate.run(() => Uint8List.fromList(
        img.encodeJpg(img.Image.fromBytes(width: w, height: h, bytes: rgba, numChannels: 4), quality: 92)));
  } catch (_) {
    return null;
  }
}
