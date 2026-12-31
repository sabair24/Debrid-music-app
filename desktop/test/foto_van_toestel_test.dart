import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/beeldmaat.dart' show imageSize;
import 'package:debridmusic/foto_van_toestel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Een eigen foto voor een artiest (Saber, 19-12-2026: "uit je fotogalerij + bestand of slepen").
Uint8List jpg(int w, int h, {int? draai}) {
  final i = img.Image(width: w, height: h);
  img.fill(i, color: img.ColorRgb8(200, 40, 40));
  if (draai != null) {
    i.exif.imageIfd.orientation = draai;
    i.exif.gpsIfd['GPSLatitudeRef'] = 'N';
  }
  return Uint8List.fromList(img.encodeJpg(i, quality: 60));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('DE KERN: een foto van een telefoon komt rechtop, en zonder waar hij genomen is', () async {
    final ruw = jpg(400, 300, draai: 6);
    expect(img.decodeJpgExif(ruw)?.imageIfd.orientation, 6, reason: 'de toets zelf: hij ligt op zijn kant');
    final f = await maakEigenFoto(ruw);
    expect(imageSize(f.bytes), (w: 300, h: 400));
    final exif = img.decodeJpgExif(f.bytes);
    expect(exif?.gpsIfd.isEmpty ?? true, isTrue);
    expect(isEigenFoto(f.adres), isTrue);
  });

  test('dezelfde foto krijgt hetzelfde adres, een andere een ander', () async {
    final a = await maakEigenFoto(jpg(400, 300)), b = await maakEigenFoto(jpg(400, 300));
    expect(a.adres, b.adres);
    expect((await maakEigenFoto(jpg(400, 301))).adres, isNot(a.adres));
  });

  test('een heel grote foto wordt zo groot als een scherm nodig heeft', () async {
    final f = await maakEigenFoto(jpg(5200, 2600));
    expect(imageSize(f.bytes), (w: 3840, h: 1920));
  });

  test('een PNG blijft zoals hij is: daar kan een doorzichtige achtergrond in zitten', () async {
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 500, height: 400, numChannels: 4)));
    expect((await maakEigenFoto(png)).bytes, png);
    final groot = Uint8List.fromList(img.encodePng(img.Image(width: 4800, height: 600)));
    expect(imageSize((await maakEigenFoto(groot)).bytes), (w: 3840, h: 480), reason: 'maar niet groter dan een scherm');
  });

  test('iets anders dan een foto zegt waarom', () async {
    Future<String> nee(Uint8List b) async {
      try {
        await maakEigenFoto(b);
        return 'geen fout';
      } on FotoFout catch (e) {
        return e.uitleg;
      }
    }

    expect(await nee(Uint8List.fromList(List.filled(4000, 65))), contains('Kies een JPG of PNG'));
    expect(await nee(Uint8List(0)), contains('Kies een JPG of PNG'));
    expect(await nee(jpg(40, 40)), contains('miniatuur'));
  });

  test('een iPhone zegt waarvoor: zonder die zin weigert Apple de app', () {
    expect(File('ios/Runner/Info.plist').readAsStringSync(), contains('<key>NSPhotoLibraryUsageDescription</key>'));
  });
}
