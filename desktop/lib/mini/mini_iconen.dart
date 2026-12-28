/// De iconen van de mini-speler: dezelfde lijnen als in de voorbeelden die Saber goedkeurde en op de gsm-widget
/// (`android/gereedschap/widget_lagen.py`), op een vak van 24 bij 24.
library;

import 'dart:ui';

const _na =
    'M4 5.6v12.8a1 1 0 0 0 1.6.8L15 13v5.5a1.2 1.2 0 0 0 1.2 1.2h1.6a1.2 1.2 0 0 0 1.2-1.2v-13a1.2 1.2 0 0 0-1.2'
    '-1.2h-1.6A1.2 1.2 0 0 0 15 5.5V11L5.6 4.8A1 1 0 0 0 4 5.6z';
const _hart = 'M12 20S3.5 15 3.5 9.2A4.7 4.7 0 0 1 12 6.5a4.7 4.7 0 0 1 8.5 2.7C20.5 15 12 20 12 20z';
const _herhaal =
    'M4 12V9.5A3.5 3.5 0 0 1 7.5 6H20M17.3 3.3 20 6l-2.7 2.7M20 12v2.5a3.5 3.5 0 0 1-3.5 3.5H4M6.7 20.7 4 18'
    'l2.7-2.7';
const _shuffle =
    'M3 7h3.5c2 0 3 1 4 2.5l3 5c1 1.5 2 2.5 4 2.5H21M3 17h3.5c1.5 0 2.5-.6 3.3-1.6M13.7 8.6C14.5 7.6 15.5 7 '
    '17.5 7H21M18.5 4.3 21.2 7l-2.7 2.7M18.5 14.3l2.7 2.7-2.7 2.7';
const _stip = 'M10.5 22.4a1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0-3 0z';

/// Elk deel: het pad, en hoe dik de lijn is (0 = gevuld).
const Map<String, List<(String, double)>> _iconen = {
  'speel': [('M7 4.5v15a1 1 0 0 0 1.5.9l12-7.5a1 1 0 0 0 0-1.8l-12-7.5A1 1 0 0 0 7 4.5z', 0)],
  'pauze': [
    (
      'M6.9 4h1.8a1.4 1.4 0 0 1 1.4 1.4v13.2a1.4 1.4 0 0 1-1.4 1.4H6.9a1.4 1.4 0 0 1-1.4-1.4V5.4A1.4 1.4 0 0 1 6.9 4z'
          'M15.3 4h1.8a1.4 1.4 0 0 1 1.4 1.4v13.2a1.4 1.4 0 0 1-1.4 1.4h-1.8a1.4 1.4 0 0 1-1.4-1.4V5.4A1.4 1.4 0 0 1 '
          '15.3 4z',
      0,
    ),
  ],
  'volgende': [(_na, 0)],
  'vorige': [(_na, 0)],
  'shuffle': [(_shuffle, 2.2)],
  'herhaal': [(_herhaal, 2.2)],
  // Aan: met een stip eronder. Alleen een andere kleur zie je niet bij een grijze hoes.
  'shuffle_aan': [(_shuffle, 2.2), (_stip, 0)],
  'herhaal_aan': [(_herhaal, 2.2), (_stip, 0)],
  'herhaal_een': [(_herhaal, 2.2), ('M11 10.7l1.5-1v5', 1.8), (_stip, 0)],
  'zachter': [('M6 12h12', 2.6)],
  'harder': [('M6 12h12M12 6v12', 2.6)],
  'hart': [(_hart, 2.2)],
  'hart_vol': [(_hart, 0), (_hart, 2.2)],
  'zones': [
    (
      'M8.5 2.8h7a2.5 2.5 0 0 1 2.5 2.5v13.4a2.5 2.5 0 0 1-2.5 2.5h-7a2.5 2.5 0 0 1-2.5-2.5V5.3a2.5 2.5 0 0 1 2.5-2.5z'
          'M8.8 14.5a3.2 3.2 0 1 0 6.4 0a3.2 3.2 0 1 0-6.4 0z',
      2,
    ),
    ('M10.5 7a1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0-3 0z', 0),
  ],
  'radio': [
    ('M9.7 12a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0-4.6 0z', 0),
    ('M8 16a5.6 5.6 0 0 1 0-8M16 8a5.6 5.6 0 0 1 0 8M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14', 2.2),
  ],
  'open': [
    ('M13.5 4.5H19.5V10.5M19.5 4.5 11.5 12.5M17.5 14v3.5a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2H10', 2.2),
  ],
  'speld': [('M9 3.5h6M10 3.5v6l-3 3.5h10l-3-3.5v-6M12 13v7.5', 2)],
  'sluit': [('M6.5 6.5l11 11M17.5 6.5l-11 11', 2.2)],
};

bool kentMiniIcoon(String naam) => _iconen.containsKey(naam);
Iterable<String> get miniIconen => _iconen.keys;

final Map<String, Path> _paden = {};

/// Teken [naam] in [vak].
void tekenMiniIcoon(Canvas c, String naam, Rect vak, Color kleur) {
  c.save();
  c.translate(vak.left, vak.top);
  c.scale(vak.width / 24, vak.height / 24);
  if (naam == 'vorige') {
    c.translate(24, 0);
    c.scale(-1, 1);
  }
  for (final (d, dik) in _iconen[naam]!) {
    c.drawPath(
      _paden[d] ??= padUit(d),
      Paint()
        ..color = kleur
        ..style = dik > 0 ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = dik
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }
  c.restore();
}

final _stuk = RegExp(r'([MmLlHhVvCcSsAaZz])|(-?(?:\d+\.\d*|\.\d+|\d+))');

/// Een pad zoals in een svg, voor zover onze iconen het nodig hebben.
Path padUit(String d) {
  final stukken = [for (final m in _stuk.allMatches(d)) m[0]!];
  final p = Path();
  var i = 0, op = '';
  var x = 0.0, y = 0.0, beginX = 0.0, beginY = 0.0, vorigeX = 0.0, vorigeY = 0.0;
  double g() => double.parse(stukken[i++]);
  // De twee vlaggen van een boog mogen aan het volgende getal vastzitten ("0 0 01.6"): zo schrijven wij ze niet.
  while (i < stukken.length) {
    if (RegExp('[A-Za-z]').hasMatch(stukken[i])) {
      op = stukken[i++];
    } else if (op == 'M') {
      op = 'L';
    } else if (op == 'm') {
      op = 'l';
    }
    final los = op == op.toLowerCase();
    final dx = los ? x : 0.0, dy = los ? y : 0.0;
    var bocht = false;
    switch (op.toUpperCase()) {
      case 'M':
        x = dx + g();
        y = dy + g();
        beginX = x;
        beginY = y;
        p.moveTo(x, y);
      case 'L':
        x = dx + g();
        y = dy + g();
        p.lineTo(x, y);
      case 'H':
        x = dx + g();
        p.lineTo(x, y);
      case 'V':
        y = dy + g();
        p.lineTo(x, y);
      case 'C' || 'S':
        final a = op.toUpperCase() == 'C' ? (dx + g(), dy + g()) : (2 * x - vorigeX, 2 * y - vorigeY);
        final b = (dx + g(), dy + g());
        x = dx + g();
        y = dy + g();
        p.cubicTo(a.$1, a.$2, b.$1, b.$2, x, y);
        vorigeX = b.$1;
        vorigeY = b.$2;
        bocht = true;
      case 'A':
        final rx = g(), ry = g(), draai = g(), groot = g() != 0, mee = g() != 0;
        x = dx + g();
        y = dy + g();
        p.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: draai, largeArc: groot, clockwise: mee);
      case 'Z':
        p.close();
        x = beginX;
        y = beginY;
    }
    if (!bocht) {
      vorigeX = x;
      vorigeY = y;
    }
  }
  return p;
}
