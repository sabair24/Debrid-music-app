import 'dart:io';
import 'dart:math' as math;

import 'package:debridmusic/beeldmaat.dart';
import 'package:debridmusic/boekje/verscherpen.dart';
import 'package:debridmusic/ffmpeg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Een bladzijde van [w] bij [h]: lichte grond, een kleurverloop en donkere "letters".
img.Image bladzijde(int w, int h) {
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    final letter = (p.y ~/ 6).isOdd && math.sin(p.x * .9 + p.y ~/ 12) > .2 && p.x > w * .1 && p.x < w * .9;
    letter ? p.setRgb(40, 35, 45) : p.setRgb(225 - p.x * 40 ~/ w, 210, 180 + p.y * 40 ~/ h);
  }
  return im;
}

/// Gemiddelde per kleur.
List<double> kleur(img.Image im) {
  final s = [0.0, 0.0, 0.0];
  for (final p in im) {
    s[0] += p.r;
    s[1] += p.g;
    s[2] += p.b;
  }
  return [for (final x in s) x / (im.width * im.height)];
}

void main() {
  final ff = Ffmpeg().pad;
  final skip = ff == null ? 'geen ffmpeg op deze machine' : null;
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('boekje_scherp'));
  tearDown(() => map.deleteSync(recursive: true));

  File blad(String naam, int w, int h) =>
      File('${map.path}/$naam.jpg')..writeAsBytesSync(img.encodeJpg(bladzijde(w, h), quality: 75));
  File uit(String naam) => File('${map.path}/$naam.helder.jpg');

  /// Vergroot viermaal, en doet dan [erbij] met het beeld.
  Motor nepMotor([img.Image Function(img.Image)? erbij]) => (van, naar) async {
        for (final f in van.listSync().whereType<File>()) {
          final im = img.decodeJpg(f.readAsBytesSync())!;
          final g = img.copyResize(im, width: im.width * 4, height: im.height * 4, interpolation: img.Interpolation.nearest);
          final naam = f.uri.pathSegments.last.replaceAll('.jpg', '.png');
          File('${naar.path}/$naam').writeAsBytesSync(img.encodePng((erbij ?? (x) => x)(g), level: 0));
        }
        return true;
      };

  Future<List<bool>?> draai(Motor m, List<File> van) => verscherpMet(ffmpeg: ff!, motor: m)([
        for (final f in van) (van: f, naar: File(f.path.replaceAll('.jpg', '.helder.jpg'))),
      ]);

  test('twee keer zo groot ernaast, en het origineel blijft zoals het was', () async {
    final a = blad('a', 300, 291), b = blad('b', 260, 300);
    final was = a.readAsBytesSync();
    expect(await draai(nepMotor(), [a, b]), [true, true]);
    expect(imageSize(uit('a').readAsBytesSync()), (w: 600, h: 582));
    expect(imageSize(uit('b').readAsBytesSync()), (w: 520, h: 600));
    expect(a.readAsBytesSync(), was);
    expect(map.listSync().length, 4, reason: 'er blijft niets tijdelijks achter');
  }, skip: skip);

  test('nooit hoger dan een gewone bladzijde', () async {
    expect(await draai(nepMotor(), [blad('a', 810, 820)]), [true]);
    expect(imageSize(uit('a').readAsBytesSync())!.h, kHoogsteBlad);
  }, skip: skip);

  // De motor mag scherper maken, niet anders: wat hij aan kleur verschuift, wordt teruggezet.
  test('DE KERN: een kleurzweem van de motor komt niet in je boekje', () async {
    final a = blad('a', 300, 300);
    img.Image zweem(img.Image im) {
      for (final p in im) {
        p.setRgb(math.min(255, p.r + 14), p.g, math.max(0, p.b - 14));
      }
      return im;
    }

    expect(await draai(nepMotor(zweem), [a]), [true]);
    final was = kleur(img.decodeJpg(a.readAsBytesSync())!), nu = kleur(img.decodeJpg(uit('a').readAsBytesSync())!);
    for (var i = 0; i < 3; i++) {
      expect(nu[i], closeTo(was[i], 2), reason: 'kleur $i');
    }
  }, skip: skip);

  test('een zwart of ander beeld telt niet: dan blijft de scan', () async {
    final a = blad('a', 300, 300);
    expect(await draai(nepMotor((im) => img.fill(im, color: img.ColorRgb8(0, 0, 0))), [a]), [false]);
    expect(await draai(nepMotor((im) => img.flipVertical(im)), [a]), [false]);
    expect(uit('a').existsSync(), isFalse);
    expect(map.listSync().length, 1);
  }, skip: skip);

  test('één bladzijde die mislukt houdt de andere niet tegen', () async {
    final a = blad('a', 300, 300), b = blad('b', 300, 300), stuk = File('${map.path}/c.jpg')..writeAsStringSync('geen beeld');
    Future<bool> m(Directory van, Directory naar) async {
      await nepMotor()(van, naar);
      File('${naar.path}/0.png').deleteSync();
      return true;
    }

    expect(await draai(m, [a, b, stuk]), [false, true, false]);
    expect(uit('b').existsSync(), isTrue);
  }, skip: skip);

  test('een motor die hier niet draait is iets anders dan een bladzijde die mislukt', () async {
    final a = blad('a', 300, 300);
    expect(await draai((_, __) async => false, [a]), isNull);
    expect(await draai((_, __) async => throw const ProcessException('motor', []), [a]), isNull);
    expect(await draai((_, __) async => true, [a]), isNull, reason: 'klaar zeggen zonder één beeld');
    expect(map.listSync().length, 1);
  }, skip: skip);

  test('de motor staat naast de app, met zijn model', () {
    expect(motorPad(map), isNull);
    final exe = File('${map.path}/verscherpen/$kMotorNaam')
      ..createSync(recursive: true);
    expect(motorPad(map), isNull, reason: 'zonder model doet hij niets');
    for (final x in ['bin', 'param']) {
      File('${map.path}/verscherpen/models/$kMotorModel.$x').createSync(recursive: true);
    }
    expect(File(motorPad(map)!).absolute.uri, exe.absolute.uri);
  });
}
