/// Waar het midden van een artiestlogo écht zit.
///
/// Saber, 16-12-2026, bij de grotere foto naast het logo: foto en logo op één hoogte. De rij zet het BESTAND in het
/// midden, en dat is niet hetzelfde: het logo van Live heeft lege ruimte bovenin, waardoor de letters 9 punten lager
/// stonden dan de foto. Gemeten over 333 bewaarde logo's: bij 13 % meer dan 4 punten ernaast, bij 5 % meer dan 12.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

/// Het midden van wat je van een beeld ziet, als deel van zijn hoogte: 0,5 is precies halverwege. [rgba] is vier bytes
/// per punt. Een zweem (schaduw, gloed) telt niet mee, en een enkel los puntje ook niet. Null: er is niets te zien.
double? zichtbaarMidden(Uint8List rgba, int breed, int hoog) {
  const zichtbaar = 40;
  final genoeg = breed < 200 ? 1 : breed ~/ 100;
  int? eerste, laatste;
  for (var y = 0; y < hoog; y++) {
    var n = 0;
    for (var i = y * breed * 4 + 3; i < (y + 1) * breed * 4; i += 4) {
      if (rgba[i] >= zichtbaar && ++n >= genoeg) break;
    }
    if (n < genoeg) continue;
    eerste ??= y;
    laatste = y;
  }
  return eerste == null ? null : (eerste + laatste! + 1) / 2 / hoog;
}

final _gemeten = Expando<double>('logo-midden');

/// Wat [meetLogoMidden] van deze bytes vond, of null als dat nog niet gebeurd is.
double? logoMidden(Uint8List logo) => _gemeten[logo];

/// Meet het midden van [logo], één keer per bytes-object ([CoverEnricher.artistArt] geeft steeds hetzelfde). Een
/// bestand dat geen beeld is of niets laat zien: het gewone midden.
Future<double> meetLogoMidden(Uint8List logo) async {
  if (_gemeten[logo] case final al?) return al;
  var midden = .5;
  try {
    // Op 96 hoog: een punt of drie op vier nauwkeurig genoeg, en een fractie van de bytes van het bestand.
    final codec = await ui.instantiateImageCodec(logo, targetHeight: 96);
    final beeld = (await codec.getNextFrame()).image;
    final rgba = await beeld.toByteData();
    if (rgba != null) {
      midden = zichtbaarMidden(rgba.buffer.asUint8List(), beeld.width, beeld.height) ?? .5;
    }
    beeld.dispose();
    codec.dispose();
  } catch (_) {/* geen beeld: dan staat de naam er als tekst, en die staat al in het midden */}
  return _gemeten[logo] = midden;
}
