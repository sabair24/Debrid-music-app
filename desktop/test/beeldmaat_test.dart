import 'dart:typed_data';

import 'package:debridmusic/beeldmaat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('de maat staat in de kop van het bestand, bij png en jpeg', () {
    final im = img.Image(width: 1200, height: 602);
    img.fill(im, color: img.ColorRgb8(10, 20, 30));
    expect(imageSize(img.encodePng(im)), (w: 1200, h: 602));
    expect(imageSize(img.encodeJpg(im)), (w: 1200, h: 602));
    expect(imageSize(Uint8List.fromList([1, 2, 3, 4])), isNull, reason: 'geen plaatje');
  });
}
