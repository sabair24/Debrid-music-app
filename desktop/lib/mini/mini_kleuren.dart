/// De kleuren van de mini-speler: dezelfde rekenregels als de widget op de gsm (Kotlin, `WidgetBeelden.kleuren`), op de
/// vlekken die de app al uit een hoes haalt (`hoesVlekken`, artwork.dart).
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

class MiniKleuren {
  const MiniKleuren({required this.vlek, required this.vol, required this.accent, required this.zweem});

  /// Vier kleuren uit de hoes, donker genoeg voor wit erop.
  final List<Color> vlek;

  /// Eén volle kleur waar wit op leesbaar is.
  final Color vol;

  /// Voor wat aanstaat.
  final Color accent;

  /// De tint over het zilver van de cd-speler.
  final Color zweem;

  /// Zonder hoes.
  static const geen = MiniKleuren(
    vlek: [Color(0xFF3E5C9A), Color(0xFF7A4FA0), Color(0xFF2F6E86), Color(0xFF39406E)],
    vol: Color(0xFF3A4C86),
    accent: Color(0xFFBFD2FF),
    zweem: Color(0xFF93AEEB),
  );

  /// [kleuren]: de vlekken, zwaarste eerst. Is er geen (een zwart-witte hoes), dan [grijs]: haar eigen hoofdkleur.
  factory MiniKleuren.uit(List<Color> kleuren, {Color? grijs}) {
    if (kleuren.isEmpty && grijs == null) return geen;
    final gekozen = [...kleuren.take(4)];
    if (gekozen.isEmpty) gekozen.add(_helder(grijs!, .42));
    final eigen = gekozen.length;
    const trap = [.3, .55, .22];
    while (gekozen.length < 4) {
      gekozen.add(_helder(gekozen[gekozen.length % eigen], trap[gekozen.length - 1]));
    }
    double fel(Color c) {
      final h = HSVColor.fromColor(c);
      return h.saturation * (.4 + h.value);
    }

    final felst = gekozen.take(eigen).reduce((a, b) => fel(b) > fel(a) ? b : a);
    return MiniKleuren(
      vlek: [for (final c in gekozen) donkerTot(c, .30)],
      vol: donkerTot(gekozen.first, .165),
      accent: _lichtVanaf(felst, .52),
      zweem: _helder(donkerTot(gekozen.first, .30), .92),
    );
  }

  static Color _helder(Color c, double v) => HSVColor.fromColor(c).withValue(v).toColor();

  /// Zo donker dat wit erop leesbaar blijft.
  static Color donkerTot(Color c, double grens) {
    var u = c;
    while (u.computeLuminance() > grens) {
      u = Color.from(alpha: 1, red: u.r * .95, green: u.g * .95, blue: u.b * .95);
    }
    return u;
  }

  /// Zo licht dat het op een donker vlak als "aan" leest.
  static Color _lichtVanaf(Color c, double grens) {
    var u = _helder(c, 1);
    while (u.computeLuminance() < grens) {
      double op(double v) => math.min(1, v + (1.012 - v) / 12);
      u = Color.from(alpha: 1, red: op(u.r), green: op(u.g), blue: op(u.b));
    }
    return u;
  }

  @override
  bool operator ==(Object other) =>
      other is MiniKleuren &&
      other.vol == vol &&
      other.accent == accent &&
      other.zweem == zweem &&
      [for (var i = 0; i < 4; i++) other.vlek[i] == vlek[i]].every((x) => x);
  @override
  int get hashCode => Object.hash(vol, accent, zweem, Object.hashAll(vlek));
}
