/// De vijf vormen van de mini-speler op de pc (Saber, 28-12-2026), als lagen op een doek.
///
/// **De maten zijn die van de goedgekeurde voorbeelden**, dezelfde als op de gsm-widget
/// (`android/gereedschap/widget_lagen.py`): een vak van 344 breed en 176, 372 of (de balk) 84 hoog. Zuiver: hier geen
/// venster, geen speler en geen klok. Wat er getekend moet worden staat in [MiniInhoud]; [miniOpmaak] geeft de lagen en
/// de knoppen en de vorm terug. Windows legt de lagen op elkaar en draait de cd (`windows/runner/mini.cpp`).
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../player.dart' show RepeatMode;
import '../widget_stand.dart';
import 'mini_iconen.dart';
import 'mini_kleuren.dart';

/// De vijf voorbeelden die Saber koos.
enum MiniVorm {
  hoes('Uit de hoes'),
  zwevend('Zwevende cd'),
  opkomst('Opkomst'),
  balk('Balk'),
  discman('Discman');

  const MiniVorm(this.naam);
  final String naam;

  static MiniVorm van(String? naam) => values.firstWhere((v) => v.name == naam, orElse: () => hoes);
}

/// Ruimte rond de vorm: voor de schaduw, en erboven voor het speldje en het kruisje.
const kMiniRand = 14.0;
const kMiniKop = 30.0;

/// De lagen, van onder naar boven.
const kLaagOnder = 0,
    kLaagVoortgang = 5,
    kLaagSchaduw = 9,
    kLaagSchijf = 10,
    kLaagGlans = 11,
    kLaagKaart = 12,
    kLaagAchter = 13,
    kLaagBoven = 20,
    kLaagTijd = 30,
    kLaagDruk = 40,
    kLaagKop = 50;

/// Wat er op het venster staat.
class MiniInhoud {
  const MiniInhoud({
    required this.vorm,
    required this.groot,
    required this.stand,
    this.kleuren = MiniKleuren.geen,
    this.hoes,
    this.schijf,
    this.achter,
    this.klein = const {},
    this.plek = Duration.zero,
    this.om = false,
    this.boven = false,
    this.leeg = false,
    this.letter = 'Inter',
  });

  final MiniVorm vorm;
  final bool groot;
  final WidgetStand stand;
  final MiniKleuren kleuren;
  final ui.Image? hoes, schijf, achter;

  /// De hoezen van Straks en van de laatste platen, op bestandsnaam.
  final Map<String, ui.Image> klein;
  final Duration plek;

  /// De cd ligt omgedraaid: je ziet de achterkant van de hoes.
  final bool om;

  /// Het speldje: altijd bovenop.
  final bool boven;

  /// Er staat niets klaar: de laatste platen.
  final bool leeg;
  final String letter;

  bool get speelt => stand.speelt;
}

/// Eén laag. [vak] op schaal 1, in het venster. Zelfde [sleutel]: zelfde beeld, dus niet opnieuw tekenen.
class MiniLaag {
  const MiniLaag(this.z, this.vak, this.sleutel, this.teken, {this.zicht = true, this.klem});
  final int z;
  final Rect vak;
  final Object sleutel;

  /// Met de oorsprong van het venster als nulpunt.
  final void Function(Canvas c) teken;
  final bool zicht;

  /// Buiten dit vlak is de laag niet te zien.
  final RRect? klem;
}

/// Iets om op te drukken. [waarde]: een schuif; van een plek op het venster naar 0–1.
class MiniKnop {
  const MiniKnop(this.id, this.vak, {this.waarde, this.args = const {}, this.rond = true});
  final String id;
  final Rect vak;
  final double Function(Offset plek)? waarde;
  final Map<String, Object?> args;

  /// Licht er een rondje op onder de muis?
  final bool rond;
}

class MiniOpmaak {
  const MiniOpmaak({required this.maat, required this.lagen, required this.knoppen, required this.vorm});
  final Size maat;
  final List<MiniLaag> lagen;
  final List<MiniKnop> knoppen;

  /// Waar het venster is; ernaast klik je op wat eronder ligt.
  final List<RRect> vorm;
}

Size miniMaat(MiniVorm vorm, bool groot) => Size(
  344 + 2 * kMiniRand,
  (groot
          ? 372
          : vorm == MiniVorm.balk
          ? 84
          : 176) +
      kMiniKop +
      kMiniRand,
);

MiniOpmaak miniOpmaak(MiniInhoud i) => _Bouw(i).maak();

const _wit = Color(0xFFFFFFFF);
const _zacht = Color(0xD4FFFFFF);
const _bijnaZwart = Color(0xFF16130F);
const _inkt = Color(0xFF1D2A14);
const _kunstInkt = Color(0xFF22242A);
const _donker = Color(0xCC0F0D13);

class _Bouw {
  _Bouw(this.i);
  final MiniInhoud i;
  final lagen = <MiniLaag>[];
  final knoppen = <MiniKnop>[];
  final vormen = <RRect>[];

  /// Wat op de bovenste laag komt, in volgorde.
  final _boven = <void Function(Canvas c)>[];
  final _onder = <void Function(Canvas c)>[];
  static const _nul = Offset(kMiniRand, kMiniKop);

  WidgetStand get st => i.stand;
  MiniKleuren get kl => i.kleuren;
  double get hoog => miniMaat(i.vorm, i.groot).height - kMiniKop - kMiniRand;
  Rect _r(double l, double t, double b, double h) => Rect.fromLTWH(l, t, b, h).shift(_nul);
  Rect get _heel => Offset.zero & miniMaat(i.vorm, i.groot);

  MiniOpmaak maak() {
    if (i.leeg) {
      _leeg();
    } else {
      switch (i.vorm) {
        case MiniVorm.hoes:
          i.groot ? _hoesGroot() : _hoesKlein();
        case MiniVorm.zwevend:
          i.groot ? _zwevendGroot() : _zwevendKlein();
        case MiniVorm.opkomst:
          i.groot ? _opkomstGroot() : _opkomstKlein();
        case MiniVorm.balk:
          _balk();
        case MiniVorm.discman:
          i.groot ? _discmanGroot() : _discmanKlein();
      }
    }
    final vol = _volume;
    lagen
      ..add(
        MiniLaag(kLaagOnder, _heel, ('onder', i.vorm, i.groot, i.leeg, kl), (c) {
          for (final t in _onder) {
            t(c);
          }
        }),
      )
      ..add(
        MiniLaag(
          kLaagBoven,
          _heel,
          (
            i.vorm, i.groot, i.leeg, kl, i.boven, vol, st.titel, st.artiest, st.waar, st.fout, st.speelt, st.shuffle, //
            st.herhaal, st.hart, st.radio, st.sleutel.isEmpty,
            Object.hashAll([...st.straks, ...st.platen, ...i.klein.keys]),
          ),
          (c) {
            for (final t in _boven) {
              t(c);
            }
          },
        ),
      )
      ..add(_kop());
    lagen.sort((a, b) => a.z.compareTo(b.z));
    return MiniOpmaak(maat: miniMaat(i.vorm, i.groot), lagen: lagen, knoppen: knoppen, vorm: vormen);
  }

  // ── Bouwstenen ────────────────────────────────────────────────────────────

  /// Een gevuld vlak met zijn schaduw.
  void _vlak(Rect r, double straal, void Function(Canvas c, Rect r) vul) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(straal));
    vormen.add(rr);
    _onder.add((c) {
      _schaduw(c, rr);
      c.save();
      c.clipRRect(rr);
      vul(c, r);
      c.restore();
    });
  }

  void _schaduw(Canvas c, RRect rr) => c.drawRRect(
    rr.shift(const Offset(0, 3)),
    Paint()
      ..color = const Color(0x59000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
  );

  /// De vier kleuren als zachte vlekken, zoals in de voorbeelden.
  void _verloop(Canvas c, Rect r) {
    c.drawRect(r, Paint()..color = kl.vlek[3]);
    void vlek(Color kleur, double x, double y, double rx, double ry) {
      c.save();
      c.translate(r.left + x * r.width, r.top + y * r.height);
      c.scale(rx * r.width, ry * r.height);
      c.drawCircle(
        Offset.zero,
        1,
        Paint()..shader = ui.Gradient.radial(Offset.zero, 1, [kleur, kleur.withValues(alpha: 0)]),
      );
      c.restore();
    }

    vlek(kl.vlek[2], .72, 1.08, .8, 1);
    vlek(kl.vlek[1], 1, .12, .7, 1.2);
    vlek(kl.vlek[0], .08, 0, .75, 1.1);
    c.drawRect(r, Paint()..color = const Color(0x380A080C));
  }

  void _pil(double l, double t, double b, double h, {double straal = 24, bool eigen = false}) {
    final rr = RRect.fromRectAndRadius(_r(l, t, b, h), Radius.circular(straal));
    if (eigen) vormen.add(rr);
    _boven.add((c) {
      if (eigen) _schaduw(c, rr);
      c.drawRRect(rr, Paint()..color = _donker);
    });
  }

  /// Een knop met zijn midden op [x], [y].
  void _knop(
    String id,
    double x,
    double y, {
    double maat = 44,
    double ic = 24,
    Color? kleur,
    bool glas = false,
    bool rond = false,
    double? breed,
    String? beeld,
  }) {
    final m = Offset(x, y) + _nul;
    knoppen.add(MiniKnop(id, Rect.fromCenter(center: m, width: breed ?? maat, height: maat)));
    if (glas) {
      vormen.add(RRect.fromRectAndRadius(Rect.fromCircle(center: m, radius: maat / 2), Radius.circular(maat / 2)));
    }
    final (naam, k) = _beeld(id);
    _boven.add((c) {
      if (glas) {
        c.drawCircle(m, maat / 2, Paint()..color = const Color(0xCC14121A));
        c.drawCircle(m, maat / 2 - .5, _lijn(1, const Color(0x38FFFFFF)));
      } else if (rond) {
        c.drawCircle(m, maat / 2, Paint()..color = const Color(0x3D000000));
      }
      tekenMiniIcoon(c, beeld ?? naam, Rect.fromCenter(center: m, width: ic, height: ic), kleur ?? k);
    });
  }

  /// Welk icoon bij een knop hoort, en in welke kleur: aan is de kleur van de hoes, met een stip.
  (String, Color) _beeld(String id) => switch (id) {
    'shuffle' => st.shuffle ? ('shuffle_aan', kl.accent) : ('shuffle', const Color(0xA5FFFFFF)),
    'herhaal' => switch (st.herhaal) {
      RepeatMode.off => ('herhaal', const Color(0xA5FFFFFF)),
      RepeatMode.all => ('herhaal_aan', kl.accent),
      RepeatMode.one => ('herhaal_een', kl.accent),
    },
    'hart' => st.hart == true ? ('hart_vol', const Color(0xFFFF5A73)) : ('hart', _wit),
    'radio' => ('radio', st.radio ? kl.accent : _wit),
    'open' => ('open', const Color(0xCCFFFFFF)),
    'speel' => (st.speelt ? 'pauze' : 'speel', _bijnaZwart),
    _ => (id, _wit),
  };

  /// Een rij knoppen, elk even breed, in het vak van [l] tot [r].
  void _rij(List<String> ids, double l, double r, double t, {double h = 44, double pp = 44}) {
    final b = (r - l) / ids.length;
    for (final (n, id) in ids.indexed) {
      final x = l + b * (n + .5), y = t + h / 2;
      id == 'speel' ? _speel(x, y, pp) : _knop(id, x, y, maat: h, breed: b);
    }
  }

  void _speel(double x, double y, double maat) {
    final m = Offset(x, y) + _nul;
    knoppen.add(MiniKnop('speel', Rect.fromCircle(center: m, radius: maat / 2)));
    _boven.add((c) {
      c.drawCircle(m, maat / 2, Paint()..color = _wit);
      tekenMiniIcoon(
        c,
        st.speelt ? 'pauze' : 'speel',
        Rect.fromCenter(center: m, width: maat * .46, height: maat * .46),
        _bijnaZwart,
      );
    });
  }

  int? get _volume => st.volume;

  /// Een echte schuif: slepen, tikken, of met het wiel.
  void _schuif(double l, double t, double b, {double h = 44}) {
    final v = _volume;
    if (v == null) return;
    final vak = _r(l, t, b, h), y = vak.center.dy, van = vak.left + 7, tot = vak.right - 7;
    knoppen.add(MiniKnop('volume', vak, rond: false, waarde: (p) => ((p.dx - van) / (tot - van)).clamp(0.0, 1.0)));
    _boven.add((c) {
      final x = van + (tot - van) * v / 100;
      c.drawLine(Offset(van, y), Offset(tot, y), _lijn(6, const Color(0x4DFFFFFF), rond: true));
      if (v > 0) c.drawLine(Offset(van, y), Offset(x, y), _lijn(6, _wit, rond: true));
      c.drawCircle(
        Offset(x, y + 1),
        8,
        Paint()
          ..color = const Color(0x40000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
      c.drawCircle(Offset(x, y), 7, Paint()..color = _wit);
    });
  }

  void _zachterHarder(List<(String, double, double)> plekken, {double maat = 44}) {
    if (_volume == null) return;
    for (final (id, x, y) in plekken) {
      _knop(id, x, y, maat: maat);
    }
  }

  /// De knopjes rechtsboven onder elkaar, in de grote vormen.
  void _extra(List<String> ids, double x, double t) {
    for (final (n, id) in ids.indexed) {
      if (id == 'hart' && st.hart == null) continue;
      _knop(id, x, t + 22 + 50 * n, rond: true, kleur: id == 'open' ? _wit : null);
    }
  }

  // ── De cd ─────────────────────────────────────────────────────────────────

  String get _schijfSleutel => st.schijf ?? '${st.hoes}|${st.vinyl}';

  /// De cd met zijn vaste glans, en [kaart]: waar de achterkant van de hoes komt als je hem omdraait.
  void _cd(double l, double t, double m, Rect kaart, {RRect? klem, bool schaduw = true}) {
    final vak = _r(l, t, m, m), r = m / 2;
    final sleutel = (_schijfSleutel, i.schijf != null, i.hoes != null, kl);
    if (schaduw) {
      final ruim = vak.inflate(m * .08);
      lagen.add(
        MiniLaag(
          kLaagSchaduw,
          ruim,
          'schaduw',
          (c) {
            c.drawCircle(
              vak.center + Offset(0, m * .025),
              r * .985,
              Paint()
                ..color = const Color(0x8C000000)
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, m * .022),
            );
          },
          zicht: !i.om,
          klem: klem,
        ),
      );
    }
    lagen
      ..add(MiniLaag(kLaagSchijf, vak, sleutel, (c) => _schijf(c, vak), zicht: !i.om, klem: klem))
      ..add(MiniLaag(kLaagGlans, vak, st.vinyl && st.schijf == null, (c) => _glans(c, vak), zicht: !i.om, klem: klem));
    if (i.vorm != MiniVorm.hoes) {
      _kaart(kLaagAchter, kaart, zicht: i.om, achterkant: true);
      knoppen.add(MiniKnop('omdraaien', i.om ? kaart.shift(_nul) : vak, rond: false));
    }
  }

  void _kaart(int z, Rect plek, {required bool zicht, required bool achterkant}) {
    final vak = plek.shift(_nul);
    final rr = RRect.fromRectAndRadius(vak, const Radius.circular(8));
    final sleutel = achterkant
        ? ('achter', st.achter, st.hoes, i.achter != null, i.hoes != null, st.album, st.artiest, kl)
        : ('voor', st.hoes, i.hoes != null, kl);
    lagen.add(
      MiniLaag(z, vak.inflate(8), sleutel, (c) {
        _schaduw(c, rr);
        c.save();
        c.clipRRect(rr);
        achterkant ? _achterkant(c, vak) : _hoes(c, vak, i.hoes);
        c.restore();
      }, zicht: zicht),
    );
  }

  /// Vierkant uit het midden; zonder hoes de kleuren met een muzieknoot, nooit een leeg vak.
  void _hoes(Canvas c, Rect vak, ui.Image? b) {
    if (b != null) {
      final z = math.min(b.width, b.height).toDouble();
      final van = Rect.fromCenter(center: Offset(b.width / 2, b.height / 2), width: z, height: z);
      c.drawImageRect(b, van, vak, Paint()..filterQuality = FilterQuality.medium);
      return;
    }
    _verloop(c, vak);
    final m = vak.width / 24, p = Paint()..color = const Color(0xB3FFFFFF);
    c.save();
    c.translate(vak.left, vak.top);
    c.scale(m);
    c.drawCircle(const Offset(9.2, 16), 2.6, p);
    c.drawRect(const Rect.fromLTRB(10.6, 6.6, 11.8, 16), p);
    c.drawPath(padUit('M10.6 6.6L16.4 5.2L16.4 8.4L10.6 9.8z'), p);
    c.restore();
  }

  /// De scan van de cd, of dezelfde getekende cd of plaat als in de app (ui/getekende_schijf.dart).
  void _schijf(Canvas c, Rect vak) {
    final r = vak.width / 2, m = vak.center;
    final double gat;
    c.saveLayer(vak, Paint());
    c.save();
    c.clipPath(Path()..addOval(vak.deflate(r * .005)));
    if (i.schijf != null) {
      _hoes(c, vak, i.schijf);
      gat = r * .127;
    } else {
      final lijn = _lijn(1, _wit);
      if (st.vinyl) {
        c.drawCircle(
          m,
          r,
          Paint()
            ..shader = ui.Gradient.radial(
              m,
              r,
              const [Color(0xFF2B2E36), Color(0xFF111216), Color(0xFF060607)],
              const [0, .5, 1],
            ),
        );
        for (var n = 0; n < 26; n++) {
          c.drawCircle(
            m,
            r * (.36 + n * .024),
            lijn
              ..strokeWidth = math.max(.4, r * .006)
              ..color = Color.fromRGBO(255, 255, 255, n % 3 == 0 ? .07 : .03),
          );
        }
      } else {
        c.drawCircle(
          m,
          r,
          Paint()
            ..shader = ui.Gradient.radial(
              m,
              r,
              const [Color(0xFFE9ECF1), Color(0xFFC9CED8), Color(0xFFAEB4C0)],
              const [0, .7, 1],
            ),
        );
        for (var n = 0; n < 14; n++) {
          c.drawCircle(
            m,
            r * (.38 + n * .043),
            lijn
              ..strokeWidth = math.max(.4, r * .004)
              ..color = Color.fromRGBO(255, 255, 255, n.isEven ? .1 : .05),
          );
        }
      }
      final etiket = Rect.fromCircle(center: m, radius: r * .34);
      c.save();
      c.clipPath(Path()..addOval(etiket));
      _hoes(c, etiket, i.hoes);
      c.restore();
      gat = r * (st.vinyl ? .025 : .06);
    }
    c.restore();
    c.drawCircle(m, gat, Paint()..blendMode = BlendMode.clear);
    c.drawCircle(m, r * .985, _lijn(r * .02, const Color(0x4DFFFFFF)));
    c.restore();
  }

  /// Het licht op de schijf. Staat stil terwijl hij eronder draait, zoals op een echte cd.
  void _glans(Canvas c, Rect vak) {
    final r = vak.width / 2, m = vak.center, vinyl = st.vinyl && st.schijf == null;
    const niets = Color(0x00FFFFFF);
    final (kleuren, stops) = vinyl
        ? (
            const [niets, Color(0x24FFFFFF), niets, niets, Color(0x18FFFFFF), niets, niets],
            const [0.0, .06, .12, .5, .56, .62, 1.0],
          )
        : (
            const [
              niets, niets, Color(0x1FFF9AD0), Color(0x59FFFFFF), Color(0x269BE7FF), niets, niets, Color(0x1CA6FFCB), //
              Color(0x40FFFFFF), Color(0x22C7A6FF), niets, niets,
            ],
            const [0.0, .04, .07, .11, .15, .19, .54, .57, .61, .65, .69, 1.0],
          );
    c.saveLayer(vak, Paint());
    c.save();
    c.translate(m.dx, m.dy);
    c.rotate((vinyl ? -45 : 210) * math.pi / 180);
    c.drawCircle(Offset.zero, r * .99, Paint()..shader = ui.Gradient.sweep(Offset.zero, kleuren, stops));
    c.restore();
    c.drawCircle(m, r * .127, Paint()..blendMode = BlendMode.clear);
    c.restore();
  }

  /// De achterkant van de hoes. Is er geen, dan een kaartje met de plaat erop.
  void _achterkant(Canvas c, Rect vak) {
    void waas(ui.Image? b, Color donker) {
      c.saveLayer(
        vak,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: vak.width * .09,
            sigmaY: vak.width * .09,
            tileMode: TileMode.clamp,
          ),
      );
      _hoes(c, vak, b);
      c.restore();
      c.drawRect(vak, Paint()..color = donker);
    }

    final b = i.achter;
    if (b != null) {
      // Een achterkant is breder dan hoog: in zijn geheel laten zien, met zijn eigen kleur eromheen.
      final k = vak.width / math.max(b.width, b.height), w = b.width * k, h = b.height * k;
      if (math.min(w, h) / vak.width > .84) {
        _hoes(c, vak, b);
      } else {
        waas(b, const Color(0x66000000));
        c.drawImageRect(
          b,
          Offset.zero & Size(b.width.toDouble(), b.height.toDouble()),
          Rect.fromCenter(center: vak.center, width: w, height: h),
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
      return;
    }
    waas(i.hoes, const Color(0x8C000000));
    final m = vak.width / 100;
    c.save();
    c.translate(vak.left, vak.top);
    // Een streepjescode, zoals op elke cd uit die tijd. Voor elke plaat een andere.
    c.drawRect(Rect.fromLTRB(7 * m, 80 * m, 37 * m, 94 * m), Paint()..color = const Color(0xFFF4F2EC));
    var x = 10.0, zaad = 7;
    for (final teken in '${st.album}${st.artiest}'.codeUnits) {
      zaad = (zaad * 31 + teken) & 0x7FFFFFFF;
    }
    while (x < 33) {
      final dik = .5 + (zaad & 3) * .35;
      c.drawRect(Rect.fromLTRB(x * m, 82 * m, (x + dik) * m, 92 * m), Paint()..color = const Color(0xFF14121A));
      zaad = (zaad * 1103515245 + 12345) & 0x7FFFFFFF;
      x += dik + .6 + (zaad >> 16 & 1) * .5;
    }
    final titel = _tekst(st.album.isEmpty ? st.titel : st.album, 10 * m, dik: true, regels: 3, breed: 86 * m);
    titel.paint(c, Offset(7 * m, 7 * m));
    _tekst(st.artiest, 7.5 * m, kleur: _zacht, regels: 2, breed: 86 * m).paint(c, Offset(7 * m, 9 * m + titel.height));
    c.restore();
  }

  // ── Letters ───────────────────────────────────────────────────────────────

  TextPainter _tekst(
    String t,
    double maat, {
    Color kleur = _wit,
    bool dik = false,
    bool zwaar = false,
    int regels = 1,
    double? breed,
    TextAlign lijn = TextAlign.left,
  }) {
    return TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          fontFamily: i.letter,
          fontSize: maat,
          color: kleur,
          height: zwaar ? 1.02 : 1.2,
          fontWeight: zwaar
              ? FontWeight.w900
              : dik
              ? FontWeight.w700
              : FontWeight.w400,
          letterSpacing: zwaar ? -.02 * maat : null,
          shadows: zwaar ? const [Shadow(color: Color(0xB3000000), blurRadius: 10, offset: Offset(0, 1))] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: lijn,
      maxLines: regels,
      ellipsis: '…',
    )..layout(maxWidth: breed ?? double.infinity, minWidth: lijn == TextAlign.left ? 0 : breed ?? 0);
  }

  /// De grootste letter tussen [klein] en 1 waarop [t] in [regels] past, zonder een woord te breken.
  (double, bool) _past(
    String t,
    double maat,
    double breed,
    int regels,
    double klein, {
    bool dik = false,
    bool zwaar = false,
  }) {
    bool goed(double k) {
      final p = _tekst(t, maat * k, dik: dik, zwaar: zwaar, regels: 99, breed: breed);
      return p.computeLineMetrics().length <= regels &&
          t.split(' ').every((w) => _tekst(w, maat * k, dik: dik, zwaar: zwaar).width <= breed);
    }

    for (var k = 1.0; k > klein; k -= .04) {
      if (goed(k)) return (k, true);
    }
    return (klein, goed(klein));
  }

  /// Titel, artiest en waar het speelt. Eerst iets kleiner, dan pas een tweede regel, dan pas afbreken; [samen] is
  /// hoeveel regels er samen passen. Een melding krijgt de plek van de titel, met het nummer eronder.
  void _titels(
    double l,
    double t,
    double b,
    double groot,
    double klein, {
    int samen = 0,
    int regels = 1,
    int artiestRegels = 1,
    bool zwaar = false,
    bool midden = false,
    double? hoogte,
    bool metTijd = false,
  }) {
    final zin = st.fout, titel = zin ?? st.titel;
    var (k, past) = _past(
      titel,
      groot,
      b,
      samen > 0 ? 1 : regels,
      samen > 0
          ? .84
          : regels > 1
          ? .6
          : .8,
      dik: true,
      zwaar: zwaar,
    );
    var over = 1, titelRegels = regels;
    if (samen > 0) {
      titelRegels = past ? 1 : 2;
      if (!past) k = math.min(_past(titel, groot, b, 2, .8, dik: true).$1, .92);
      over = samen - titelRegels;
    } else if (artiestRegels > 1) {
      final n = _tekst(titel, groot * k, zwaar: zwaar, dik: true, regels: 9, breed: b).computeLineMetrics().length;
      if (n <= 2) over = artiestRegels;
    }
    final artiest = zin == null ? st.artiest : st.titel, waar = zin == null ? st.waar : null;
    final alles = [if (artiest.isNotEmpty) artiest, ?waar].join(' · ');
    final (ka, een) = _past(alles, klein, b, 1, .88);
    final (tekst, ks, n) = een || waar == null
        ? (alles, ka, zin != null ? over : 1)
        : over > 1
        ? ('$artiest\n$waar', _past(artiest, klein, b, 1, .88).$1, 2)
        : (artiest, _past(artiest, klein, b, 1, .88).$1, 1);
    final lijn = midden ? TextAlign.center : TextAlign.left;
    final p1 = _tekst(titel, groot * k, dik: true, zwaar: zwaar, regels: titelRegels, breed: b, lijn: lijn);
    final p2 = _tekst(tekst, klein * ks, kleur: zwaar ? _wit : _zacht, regels: math.max(1, n), breed: b, lijn: lijn);
    final tussen = zwaar ? 5.0 : klein * .22;
    final y = t + (hoogte == null ? 0 : (hoogte - p1.height - tussen - p2.height) / 2);
    _boven.add((c) {
      p1.paint(c, Offset(l, y) + _nul);
      p2.paint(c, Offset(l, y + p1.height + tussen) + _nul);
    });
    if (metTijd) _tijd(_r(l, y + p1.height + tussen + p2.height + 5, b, 20), 14, metDuur: true);
  }

  // ── De tijd: de enige laag die elke tel anders is ─────────────────────────

  double get _deel => st.duurMs > 0 ? (i.plek.inMilliseconds / st.duurMs).clamp(0.0, 1.0) : 0;

  void _tijd(Rect vak, double maat, {bool metDuur = false, bool rechts = false, bool klok = false, Rect? balk}) {
    final tekst = metDuur && st.duurMs > 0
        ? '${mmss(i.plek)} / ${mmss(Duration(milliseconds: st.duurMs))}'
        : mmss(i.plek);
    final stap = balk == null ? 0 : (_deel * balk.width * 2).round();
    lagen.add(
      MiniLaag(kLaagTijd, balk == null ? vak : vak.expandToInclude(balk.inflate(6)), (tekst, stap, i.vorm, i.groot), (
        c,
      ) {
        final p = klok
            ? (TextPainter(
                text: TextSpan(
                  text: tekst.padLeft(5, '0'),
                  style: TextStyle(fontFamily: 'Consolas', fontSize: maat, color: _inkt, fontWeight: FontWeight.w700),
                ),
                textDirection: TextDirection.ltr,
              )..layout())
            : _tekst(tekst, maat, kleur: metDuur ? _wit : _zacht);
        p.paint(c, Offset(rechts ? vak.right - p.width : vak.left, vak.center.dy - p.height / 2));
        if (balk != null) {
          final y = balk.center.dy, x = balk.left + balk.width * _deel;
          c.drawLine(Offset(balk.left, y), Offset(balk.right, y), _lijn(4, const Color(0x4DFFFFFF), rond: true));
          if (_deel > 0) c.drawLine(Offset(balk.left, y), Offset(x, y), _lijn(4, _wit, rond: true));
          c.drawCircle(Offset(x, y), 5, Paint()..color = _wit);
        }
      }),
    );
    if (balk != null && st.duurMs > 0) {
      knoppen.add(
        MiniKnop(
          'spoel',
          balk.inflate(9),
          rond: false,
          waarde: (p) => ((p.dx - balk.left) / balk.width).clamp(0.0, 1.0),
        ),
      );
    }
  }

  // ── A. Uit de hoes ────────────────────────────────────────────────────────

  /// De cd zit in de hoes tot er muziek speelt. Omdraaien doet hier de hoes zelf.
  void _uitDeHoes(double cdL, double cdT, double cdM, double hoesL, double hoesM) {
    final plek = Rect.fromLTWH(hoesL, hoesL, hoesM, hoesM);
    _cd(st.speelt ? cdL : hoesL + (hoesM - cdM) / 2, cdT, cdM, plek);
    _kaart(kLaagKaart, plek, zicht: !i.om, achterkant: false);
    _kaart(kLaagAchter, plek, zicht: i.om, achterkant: true);
    knoppen.add(MiniKnop('omdraaien', plek.shift(_nul), rond: false));
  }

  void _hoesKlein() {
    _vlak(_r(0, 0, 344, 176), 24, _verloop);
    _uitDeHoes(69, 17, 96, 16, 98);
    _titels(180, 18, 120, 17, 14, samen: 3);
    _knop('open', 320, 30, maat: 36, ic: 18);
    _schuif(180, 68, 148);
    _rij(const ['shuffle', 'vorige', 'speel', 'volgende', 'herhaal'], 8, 336, 126);
  }

  void _hoesGroot() {
    _vlak(_r(0, 0, 344, 372), 24, _verloop);
    _uitDeHoes(106, 22, 168, 20, 172);
    _extra(const ['hart', 'zones', 'radio', 'open'], 312, 12);
    _titels(20, 208, 304, 22, 15);
    _tijd(_r(280, 260, 46, 20), 13, rechts: true, balk: _r(20, 268, 254, 4));
    _rij(const ['shuffle', 'vorige', 'speel', 'volgende', 'herhaal'], 14, 330, 276, h: 52, pp: 52);
    _zachterHarder(const [('zachter', 30, 350), ('harder', 314, 350)]);
    _schuif(52, 328, 240);
  }

  // ── B. Zwevende cd ────────────────────────────────────────────────────────

  void _zwevendKlein() {
    _vlak(_r(80, 12, 264, 152), 24, _verloop);
    vormen.add(RRect.fromRectAndRadius(_r(6, 12, 152, 152), const Radius.circular(76)));
    _cd(6, 12, 152, const Rect.fromLTWH(21, 27, 122, 122));
    _speel(82, 88, 54);
    _titels(174, 22, 128, 17, 14, samen: 3);
    _knop('open', 322, 36, maat: 36, ic: 18);
    _schuif(174, 70, 154);
    _rij(const ['vorige', 'volgende', 'shuffle', 'herhaal'], 164, 338, 114);
  }

  void _zwevendGroot() {
    final m = const Offset(172, 150) + _nul;
    vormen.add(RRect.fromRectAndRadius(Rect.fromCircle(center: m, radius: 150), const Radius.circular(150)));
    _cd(42, 20, 260, const Rect.fromLTWH(74, 52, 196, 196));
    // Links de tijd, rechts het volume: twee bogen rond de cd.
    double hoek(Offset p) => math.atan2(p.dy - m.dy, p.dx - m.dx) * 180 / math.pi;
    Rect boog(double straal) => Rect.fromCircle(center: m, radius: straal);
    void raak(String id, double van, double tot, double straal, double Function(Offset p) waarde) {
      for (var n = 0; n < 10; n++) {
        final g = (van + (tot - van) * (n + .5) / 10) * math.pi / 180;
        knoppen.add(
          MiniKnop(
            id,
            Rect.fromCircle(center: m + Offset(math.cos(g), math.sin(g)) * straal, radius: 14),
            rond: false,
            waarde: waarde,
          ),
        );
      }
    }

    void streep(Canvas c, double straal, double van, double boogje, double dik, Color kleur) =>
        c.drawArc(boog(straal), van * math.pi / 180, boogje * math.pi / 180, false, _lijn(dik, kleur, rond: true));
    if (st.duurMs > 0) {
      final stap = (_deel * 500).round();
      lagen.add(
        MiniLaag(kLaagTijd, Rect.fromLTRB(m.dx - 150, m.dy - 120, m.dx - 80, m.dy + 120), ('boog', stap), (c) {
          streep(c, 142, 130, 100, 5, const Color(0x8C14121A));
          streep(c, 142, 130, 100, 3, const Color(0x73FFFFFF));
          if (stap > 0) streep(c, 142, 130, 100 * _deel, 5, _wit);
        }),
      );
      raak('spoel', 130, 230, 142, (p) => (((hoek(p) + 360) % 360 - 130) / 100).clamp(0.0, 1.0));
    }
    final v = _volume;
    if (v != null) {
      _boven.add((c) {
        streep(c, 142, -50, 100, 9, const Color(0x8C14121A));
        streep(c, 142, -50, 100, 7, const Color(0x4DFFFFFF));
        if (v > 0) streep(c, 142, 50, -v.toDouble(), 7, _wit);
        final g = (50 - v) * math.pi / 180;
        c.drawCircle(m + Offset(math.cos(g), math.sin(g)) * 142, 7, Paint()..color = _wit);
      });
      raak('volume', 50, -50, 142, (p) => ((50 - hoek(p)) / 100).clamp(0.0, 1.0));
    }
    _speel(172, 150, 68);
    _knop('shuffle', 22, 22, glas: true);
    _knop('herhaal', 322, 22, glas: true);
    if (st.hart != null) _knop('hart', 22, 274, glas: true);
    _knop('open', 322, 274, glas: true, ic: 20);
    _vlak(_r(0, 306, 344, 66), 33, _verloop);
    _knop('vorige', 33, 339);
    _knop('volgende', 311, 339);
    _titels(62, 306, 220, 17, 14, midden: true, hoogte: 66);
  }

  // ── C. Opkomst ────────────────────────────────────────────────────────────

  void _opkomstKlein() {
    final heel = _r(0, 0, 344, 176);
    _vlak(heel, 24, (c, r) => c.drawRect(r, Paint()..color = kl.vol));
    _cd(
      180,
      -38,
      252,
      const Rect.fromLTWH(182, 13, 150, 150),
      klem: RRect.fromRectAndRadius(heel, const Radius.circular(24)),
    );
    _titels(18, 14, 164, 26, 14, regels: 3, artiestRegels: 2, zwaar: true);
    _pil(10, 122, 132, 44);
    _rij(const ['vorige', 'speel', 'volgende'], 10, 142, 122);
    if (_volume != null) {
      _pil(190, 122, 144, 44);
      _schuif(200, 122, 124);
    }
    _knop('open', 318, 26, maat: 36, ic: 18, glas: true);
    vormen.removeLast();
  }

  void _opkomstGroot() {
    final heel = _r(0, 0, 344, 372);
    _vlak(heel, 24, (c, r) => c.drawRect(r, Paint()..color = kl.vol));
    _cd(
      -43,
      146,
      430,
      const Rect.fromLTWH(72, 152, 200, 200),
      klem: RRect.fromRectAndRadius(heel, const Radius.circular(24)),
    );
    _titels(20, 20, 252, 38, 16, regels: 2, zwaar: true, metTijd: true);
    _extra(const ['hart', 'zones', 'radio', 'open'], 312, 12);
    if (_volume != null) {
      _pil(60, 244, 224, 44);
      _zachterHarder(const [('zachter', 82, 266), ('harder', 262, 266)]);
      _schuif(104, 244, 136);
    }
    _pil(14, 298, 316, 60, straal: 30);
    _rij(const ['shuffle', 'vorige', 'speel', 'volgende', 'herhaal'], 14, 330, 298, h: 60, pp: 48);
  }

  // ── D. Balk ───────────────────────────────────────────────────────────────

  void _balk() {
    final pil = _r(16, 8, 328, 68), klem = RRect.fromRectAndRadius(pil, const Radius.circular(34));
    _vlak(pil, 34, _verloop);
    vormen.add(RRect.fromRectAndRadius(_r(3, 3, 78, 78), const Radius.circular(39)));
    // De balk loopt vol met het nummer; het gevulde deel begint meteen naast de cd.
    final tot = st.duurMs > 0 ? 76 + (344 - 76) * _deel : 0.0;
    lagen.add(
      MiniLaag(kLaagVoortgang, pil, ('vul', (tot * 2).round()), (c) {
        c.clipRRect(klem);
        c.drawRect(_r(0, 0, tot, 84), Paint()..color = const Color(0x36FFFFFF));
      }),
    );
    _cd(3, 3, 78, const Rect.fromLTWH(12, 12, 60, 60));
    _titels(90, 8, 96, 16, 13, samen: 3, hoogte: 68);
    _rij(const ['vorige', 'speel', 'volgende'], 188, 308, 20, pp: 40);
    _knop('open', 323, 42, maat: 44, ic: 16, breed: 30);
    if (!i.groot) return;
    _pil(0, 92, 344, 60, straal: 30, eigen: true);
    _knop('shuffle', 32, 122);
    _knop('herhaal', 76, 122);
    _zachterHarder(const [('zachter', 124, 122), ('harder', 312, 122)]);
    _schuif(146, 100, 144);
    _pil(0, 164, 344, 208, straal: 28, eigen: true);
    for (final (n, r) in st.straks.take(3).indexed) {
      final rij = _r(14, 178 + 60.0 * n, 264, 60), hoes = _r(14, 184 + 60.0 * n, 48, 48);
      knoppen.add(MiniKnop('straks', rij, rond: false, args: {'plek': r.plek, 'titel': r.titel}));
      final p1 = _tekst(r.titel, 15, dik: true, breed: 200), p2 = _tekst(r.artiest, 14, kleur: _zacht, breed: 200);
      _boven.add((c) {
        c.save();
        c.clipRRect(RRect.fromRectAndRadius(hoes, const Radius.circular(7)));
        _hoes(c, hoes, i.klein[r.hoes]);
        c.restore();
        final y = rij.center.dy - (p1.height + 2 + p2.height) / 2;
        p1.paint(c, Offset(hoes.right + 12, y));
        p2.paint(c, Offset(hoes.right + 12, y + p1.height + 2));
      });
    }
    if (st.straks.isEmpty) {
      final p = _tekst('Hierna komt er niets meer', 15, kleur: _zacht, regels: 2, breed: 240);
      _boven.add((c) => p.paint(c, Offset(18, 268 - p.height / 2) + _nul));
    }
    _extra(const ['hart', 'zones', 'radio'], 312, 196);
  }

  // ── E. Discman ────────────────────────────────────────────────────────────

  void _kast(double h) {
    // Een zweem, geen verf: het blijft zilver, ook bij een donkere hoes.
    Color meng(Color c) {
      double m(double a, double b) => a * (1 - .34 + .34 * b);
      return Color.from(alpha: 1, red: m(c.r, kl.zweem.r), green: m(c.g, kl.zweem.g), blue: m(c.b, kl.zweem.b));
    }

    _vlak(_r(0, 0, 344, h), 24, (c, r) {
      c.drawRect(
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            r.topLeft + Offset(r.width / 6, 0),
            r.bottomRight - Offset(r.width / 6, 0),
            [meng(const Color(0xFFE9EBEF)), meng(const Color(0xFFB9BEC8)), meng(const Color(0xFF8D939F))],
            const [0, .46, 1],
          ),
      );
    });
  }

  /// De ronde put waar de cd in ligt, en het ruitje erover.
  void _put(double l, double t, double m) {
    final vak = _r(l, t, m, m), r = m / 2, mid = vak.center;
    _onder.add((c) {
      c.drawCircle(
        mid,
        r,
        Paint()
          ..shader = ui.Gradient.radial(vak.topLeft + Offset(m * .34, m * .24), m * .7, const [
            Color(0xFF5B606B),
            Color(0xFF23252B),
          ]),
      );
      c.drawCircle(mid, r - .5, _lijn(1, const Color(0x73FFFFFF)));
      c.drawCircle(mid, r - 3.5, _lijn(3, const Color(0x59000000)));
    });
    _boven.add((c) {
      final ruit = vak.deflate(2);
      c.drawOval(
        ruit,
        Paint()
          ..shader = ui.Gradient.linear(
            ruit.topLeft,
            ruit.bottomRight,
            const [Color(0x4DFFFFFF), Color(0x00FFFFFF), Color(0x1FFFFFFF)],
            const [0, .34, 1],
          ),
      );
      c.drawCircle(mid, r - 3, _lijn(2, const Color(0x52FFFFFF)));
    });
  }

  /// Een knop van de cd-speler: licht kunststof, met een lampje als hij aan kan staan.
  void _kunst(String id, double x, double y, {double maat = 44, double ic = 22}) {
    if ((id == 'zachter' || id == 'harder') && _volume == null || id == 'hart' && st.hart == null) return;
    final m = Offset(x, y) + _nul, r = maat / 2, donker = id == 'speel';
    knoppen.add(MiniKnop(id, Rect.fromCircle(center: m, radius: r)));
    final naam = switch (id) {
      'speel' => st.speelt ? 'pauze' : 'speel',
      'hart' => st.hart == true ? 'hart_vol' : 'hart',
      'herhaal' => st.herhaal == RepeatMode.one ? 'herhaal_een' : 'herhaal',
      _ => id,
    };
    final bool? lampje = switch (id) {
      'shuffle' => st.shuffle,
      'herhaal' => st.herhaal != RepeatMode.off,
      _ => null,
    };
    _boven.add((c) {
      c.drawCircle(
        m + const Offset(0, 1.5),
        r,
        Paint()
          ..color = const Color(0x40000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      );
      c.drawCircle(
        m,
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            m - Offset(0, r),
            m + Offset(0, r),
            donker ? const [Color(0xFF3C404A), Color(0xFF17181C)] : const [Color(0xFFFAFBFC), Color(0xFFC3C7CF)],
          ),
      );
      c.drawCircle(m, r - .5, _lijn(1, donker ? const Color(0xFF0E0F12) : const Color(0xFF9DA2AC)));
      tekenMiniIcoon(
        c,
        naam,
        Rect.fromCenter(center: m, width: ic, height: ic),
        donker
            ? _wit
            : id == 'hart' && st.hart == true
            ? const Color(0xFFE5324E)
            : _kunstInkt,
      );
      if (lampje != null) {
        final p = m + Offset(maat * .33, -maat * .33);
        if (lampje) {
          c.drawCircle(
            p,
            5,
            Paint()
              ..color = const Color(0x80FF3B30)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
          );
        }
        // Uit is een licht glaasje: een donkere stip op lichte kunststof leek aan (op de gsm gezien, 28-12-2026).
        c.drawCircle(p, 3.5, Paint()..color = lampje ? const Color(0xFFFF3B30) : const Color(0xFFBFC3CC));
        if (!lampje) c.drawCircle(p, 3, _lijn(1, const Color(0xFF9A9EA8)));
      }
    });
  }

  void _scherm(double l, double t, double b, double h) {
    final r = _r(l, t, b, h), rr = RRect.fromRectAndRadius(r, const Radius.circular(9));
    _onder.add((c) {
      c.drawRRect(
        rr,
        Paint()
          ..shader = ui.Gradient.linear(
            r.topLeft,
            r.bottomLeft,
            const [Color(0xFFA3B38E), Color(0xFFB9C9A3), Color(0xFFBDCDA8)],
            const [0, .18, 1],
          ),
      );
      c.drawRRect(rr.deflate(.5), _lijn(1, const Color(0x66404A34)));
    });
  }

  void _lcd(String t, double l, double y, double b, double h) =>
      _boven.add((c) => tekenLcd(c, t, _r(l, y, b, h), _inkt, i.letter));

  void _discmanKlein() {
    _kast(176);
    _put(10, 8, 160);
    _cd(18, 16, 144, const Rect.fromLTWH(36, 34, 108, 108), schaduw: false);
    _scherm(180, 10, 152, 56);
    final (een, twee, waar) = lcdRegels(st);
    final uren = st.duurMs >= 3600000;
    _lcd(een, 191, 17, 133, 12);
    _lcd(twee, 191, 31.5, 133, 10);
    // Een tijd met uren erbij laat naast zich geen plaats voor de speaker.
    if (!uren) _lcd(waar, 246, 48.5, 80, 10);
    _tijd(_r(191, 43, uren ? 80 : 50, 20), 15, klok: true);
    for (final (n, id) in const ['vorige', 'speel', 'volgende'].indexed) {
      _kunst(id, 180 + 152 / 3 * (n + .5), 95);
    }
    for (final (n, id) in const ['shuffle', 'zachter', 'harder', 'open'].indexed) {
      _kunst(id, 180 + 38 * (n + .5), 145, maat: 36, ic: id == 'open' ? 15 : 19);
    }
  }

  void _discmanGroot() {
    _kast(372);
    _put(51, 12, 242);
    _cd(62, 23, 220, const Rect.fromLTWH(90, 51, 164, 164), schaduw: false);
    _kunst('shuffle', 36, 36);
    _kunst('herhaal', 308, 36);
    _kunst('open', 308, 82, maat: 36, ic: 15);
    _kunst('zachter', 36, 230);
    _kunst('harder', 308, 230);
    _scherm(20, 262, 304, 50);
    final (een, twee, waar) = lcdRegels(st);
    _lcd(een, 32, 271, 220, 16);
    _lcd([twee, if (st.fout == null) waar].where((t) => t.isNotEmpty).join(' · '), 32, 294, 220, 11);
    _tijd(_r(252, 274, 61, 26), st.duurMs >= 3600000 ? 15 : 21, klok: true, rechts: true);
    for (final (n, id) in const ['hart', 'vorige', 'speel', 'volgende', 'zones'].indexed) {
      _kunst(id, 14 + 316 / 5 * (n + .5), 342);
    }
  }

  // ── Er speelt niets ───────────────────────────────────────────────────────

  void _plaat(int n, double x, double y, double m) {
    if (n >= st.platen.length) return;
    final p = st.platen[n], vak = _r(x, y, m, m);
    knoppen.add(MiniKnop('plaat', vak, rond: false, args: {'sleutel': p.sleutel}));
    _boven.add((c) {
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(vak, const Radius.circular(9)));
      _hoes(c, vak, i.klein[p.hoes]);
      c.restore();
    });
  }

  void _schud(double t, double h) {
    final vak = _r(16, t, 312, h), p = _tekst('Shuffle alles', 15, dik: true, kleur: _bijnaZwart);
    knoppen.add(MiniKnop('schud', vak, rond: false));
    _boven.add((c) {
      c.drawRRect(RRect.fromRectAndRadius(vak, Radius.circular(h / 2)), Paint()..color = _wit);
      final x = vak.center.dx - (28 + p.width) / 2;
      tekenMiniIcoon(c, 'shuffle', Rect.fromLTWH(x, vak.center.dy - 10, 20, 20), _bijnaZwart);
      p.paint(c, Offset(x + 28, vak.center.dy - p.height / 2));
    });
  }

  void _leeg() {
    final verder = st.sleutel.isNotEmpty;
    void woord(double maat, double y) {
      final p = _tekst(st.platen.isEmpty ? 'Debrid Music' : 'Verder met', maat, dik: true);
      _boven.add((c) => p.paint(c, Offset(18, y) + _nul));
    }

    if (i.vorm == MiniVorm.balk && !i.groot) {
      _vlak(_r(0, 8, 344, 68), 34, _verloop);
      for (var n = 0; n < 4; n++) {
        _plaat(n, 24 + 46.0 * n, 22, 40);
      }
      if (verder) _knop('verder', 230, 42, beeld: 'speel', ic: 22, kleur: _wit);
      _knop('schud', 272, 42, beeld: 'shuffle', kleur: _wit);
      _knop('open', 314, 42, ic: 16);
    } else if (i.groot) {
      _vlak(_r(0, 0, 344, 372), 24, _verloop);
      woord(20, 18);
      for (var n = 0; n < 4; n++) {
        _plaat(n, 50 + 132.0 * (n % 2), 63 + 122.0 * (n ~/ 2), 112);
      }
      if (verder) _knop('verder', 268, 30, beeld: 'speel', rond: true, kleur: _wit);
      _knop('open', 314, 30, ic: 20);
      _schud(312, 46);
    } else {
      _vlak(_r(0, 0, 344, 176), 24, _verloop);
      woord(16, 14);
      for (var n = 0; n < 4; n++) {
        _plaat(n, 16.5 + 81.0 * n, 45, 68);
      }
      if (verder) _knop('verder', 278, 24, maat: 36, ic: 18, beeld: 'speel', rond: true, kleur: _wit);
      _knop('open', 318, 24, maat: 36, ic: 18);
      _schud(124, 40);
    }
  }

  // ── Het speldje en het kruisje, erboven en alleen met de muis erbij ───────

  MiniLaag _kop() {
    final b = miniMaat(i.vorm, i.groot).width, vak = Rect.fromLTWH(b - kMiniRand - 66, 2, 60, 26);
    return MiniLaag(kLaagKop, vak, ('kop', i.boven, kl.accent), (c) {
      c.drawRRect(RRect.fromRectAndRadius(vak, const Radius.circular(13)), Paint()..color = const Color(0xE614121A));
      c.drawRRect(
        RRect.fromRectAndRadius(vak.deflate(.5), const Radius.circular(12.5)),
        _lijn(1, const Color(0x38FFFFFF)),
      );
      tekenMiniIcoon(
        c,
        'speld',
        Rect.fromCenter(center: Offset(vak.left + 17, vak.center.dy), width: 16, height: 16),
        i.boven ? kl.accent : const Color(0xB3FFFFFF),
      );
      tekenMiniIcoon(
        c,
        'sluit',
        Rect.fromCenter(center: Offset(vak.right - 17, vak.center.dy), width: 15, height: 15),
        _wit,
      );
    }, zicht: false);
  }
}

/// Waar het speldje en het kruisje zitten, zolang de muis op het venster staat.
({RRect vlak, List<MiniKnop> knoppen}) miniKop(MiniVorm vorm, bool groot) {
  final b = miniMaat(vorm, groot).width, vak = Rect.fromLTWH(b - kMiniRand - 66, 2, 60, 26);
  // Tot aan de vorm: anders is de muis onderweg even van het venster af, en is het weer weg.
  return (
    vlak: RRect.fromRectAndRadius(Rect.fromLTRB(vak.left, vak.top, vak.right, kMiniKop + 26), const Radius.circular(8)),
    knoppen: [
      MiniKnop('speld', Rect.fromLTWH(vak.left, vak.top, 30, 26)),
      MiniKnop('sluit', Rect.fromLTWH(vak.left + 30, vak.top, 30, 26)),
    ],
  );
}

Paint _lijn(double dik, Color kleur, {bool rond = false}) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = dik
  ..strokeCap = rond ? StrokeCap.round : StrokeCap.butt
  ..color = kleur;

String mmss(Duration d) {
  final s = d.inSeconds, mm = '${s ~/ 60 % 60}', ss = '${s % 60}'.padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${mm.padLeft(2, '0')}:$ss' : '$mm:$ss';
}

// ── Het schermpje van de cd-speler ──────────────────────────────────────────

/// Letters van vijf bij zeven puntjes, zoals op een lcd-schermpje: per letter vijf kolommen, onderste bit boven. Vanaf
/// de spatie (32) tot en met ~ (126).
const _punten =
    '0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0008070300 001C224100 '
    '0041221C00 2A1C7F1C2A 08083E0808 0080703000 0808080808 0000606000 2010080402 3E5149453E 00427F4000 '
    '7249494946 2141494D33 1814127F10 2745454539 3C4A494931 4121110907 3649494936 464949291E 0036360000 '
    '0040340000 0008142241 1414141414 0041221408 0201590906 3E415D594E 7C1211127C 7F49494936 3E41414122 '
    '7F4141413E 7F49494941 7F09090901 3E41415173 7F0808087F 00417F4100 2040413F01 7F08142241 7F40404040 '
    '7F021C027F 7F0408107F 3E4141413E 7F09090906 3E4151215E 7F09192946 2649494932 03017F0103 3F4040403F '
    '1F2040201F 3F4038403F 6314081463 0304780403 6159494D43 007F414100 0204081020 0041417F00 0402010204 '
    '4040404040 0003070800 2054547840 7F28444438 3844444428 384444287F 3854545418 00087E0902 18A4A49C78 '
    '7F08040478 00447D4000 2040403D00 7F10284400 00417F4000 7C04780478 7C08040478 3844444438 FC18242418 '
    '18242418FC 7C08040408 4854545424 04043F4424 3C4040207C 1C2040201C 3C4030403C 4428102844 4C9090907C '
    '4464544C44 0008364100 0000770000 0041360800 0201020402';

final List<List<int>> _letters = [
  for (final h in _punten.split(' ')) [for (var n = 0; n < 5; n++) int.parse(h.substring(n * 2, n * 2 + 2), radix: 16)],
];

const _gewoon = {
  'àáâãäåā': 'a',
  'èéêëēė': 'e',
  'ìíîïī': 'i',
  'òóôõöøō': 'o',
  'ùúûüū': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ýÿ': 'y',
  'š': 's',
  'ž': 'z', //
  'ÀÁÂÃÄÅĀ': 'A',
  'ÈÉÊËĒĖ': 'E',
  'ÌÍÎÏĪ': 'I',
  'ÒÓÔÕÖØŌ': 'O',
  'ÙÚÛÜŪ': 'U',
  'Ç': 'C',
  'Ñ': 'N',
  'Ý': 'Y',
  'Š': 'S',
  'Ž': 'Z',
  '’‘': "'", '“”': '"', '–—·': '-',
};

/// Zonder accenten, in tekens die het schermpje kent.
String lcdTekst(String t) {
  final uit = StringBuffer();
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    uit.write(switch (c) {
      'ß' => 'ss',
      'æ' => 'ae',
      'Æ' => 'Ae',
      'œ' => 'oe',
      '…' => '...',
      _ => _gewoon.entries.where((e) => e.key.contains(c)).firstOrNull?.value ?? c,
    });
  }
  return uit.toString();
}

/// Wat er op het schermpje staat: titel, artiest en waar het speelt. Een melding krijgt de plaats van de titel.
(String, String, String) lcdRegels(WidgetStand st) =>
    st.fout != null ? (st.fout!, st.titel, st.waar ?? '') : (st.titel, st.artiest, st.waar ?? '');

List<int> _kolommen(String s) => [
  for (final u in s.codeUnits) ...[
    if (u == 32) ...[0, 0] else ..._kaal(_letters[u - 32]),
    0,
  ],
];

/// [kaal] zoals het op een schermpje van [breed] bij [hoog] past, en hoe groot een puntje is. Acht rijen: zeven voor de
/// letter, één voor de staart van een g of een y. Een lange naam wordt eerst iets kleiner, dan pas afgekapt.
(String, double) lcdPassend(String kaal, double breed, double hoog) {
  final stap = (breed / math.max(1, _kolommen(kaal).length)).clamp(hoog / 8 * .66, hoog / 8), past = breed ~/ stap;
  if (_kolommen(kaal).length <= past) return (kaal, stap);
  var tekst = kaal;
  while (tekst.isNotEmpty && _kolommen('$tekst..').length > past) {
    tekst = tekst.substring(0, tekst.length - 1);
  }
  return ('${tekst.trimRight()}..', stap);
}

void tekenLcd(Canvas c, String t, Rect vak, Color inkt, String letter) {
  if (t.isEmpty) return;
  final kaal = lcdTekst(t);
  if (kaal.codeUnits.any((u) => u < 32 || u > 126)) {
    // Letters die zo'n schermpje niet kent: dan gewone letters.
    (TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          fontFamily: letter,
          fontSize: vak.height * .86,
          height: 1,
          color: inkt,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: vak.width)).paint(c, vak.topLeft);
    return;
  }
  final (tekst, stap) = lcdPassend(kaal, vak.width, vak.height);
  final op = (vak.height - 8 * stap) / 2;
  final p = Paint()..color = inkt;
  for (final (x, bits) in _kolommen(tekst).indexed) {
    for (var y = 0; y < 8; y++) {
      if (bits >> y & 1 == 1) c.drawCircle(vak.topLeft + Offset((x + .5) * stap, op + (y + .5) * stap), stap * .46, p);
    }
  }
}

List<int> _kaal(List<int> k) {
  var van = 0, tot = k.length;
  while (van < tot && k[van] == 0) {
    van++;
  }
  while (tot > van && k[tot - 1] == 0) {
    tot--;
  }
  return k.sublist(van, tot);
}
