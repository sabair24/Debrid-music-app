import 'dart:io';
import 'dart:ui' as ui;

import 'package:debridmusic/mini/mini_iconen.dart';
import 'package:debridmusic/mini/mini_kleuren.dart';
import 'package:debridmusic/mini/mini_teken.dart';
import 'package:debridmusic/player.dart' show RepeatMode;
import 'package:debridmusic/widget_stand.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// De mini-speler op de pc (Saber, 28-12-2026): de vijf vormen, zuiver getekend. Met MINI_UIT=<map> ook als plaatjes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  WidgetStand stand({
    String titel = 'Zomeravond',
    String artiest = 'Debrid Music',
    bool speelt = true,
    int? volume = 60,
    bool? hart = true,
    String? waar,
    String? fout,
    bool vinyl = false,
    int duur = 200000,
    String sleutel = 's',
    RepeatMode herhaal = RepeatMode.one,
  }) => WidgetStand(
    sleutel: sleutel,
    titel: titel,
    artiest: artiest,
    album: 'Zomeravond',
    speelt: speelt,
    positieMs: 0,
    duurMs: duur, //
    op: 0,
    shuffle: true,
    herhaal: herhaal,
    volume: volume,
    hart: hart,
    waar: waar,
    fout: fout,
    vinyl: vinyl,
    straks: const [
      StraksRegel(plek: 4, titel: 'Laatste tram naar huis', artiest: 'Debrid Music'),
      StraksRegel(plek: 5, titel: 'Neon', artiest: 'Debrid Music'),
      StraksRegel(plek: 6, titel: 'Een heel erg lange titel die nergens past', artiest: 'Iemand met een lange naam'),
    ],
    platen: const [
      WidgetPlaat(sleutel: 'a', titel: 'A'), WidgetPlaat(sleutel: 'b', titel: 'B'), //
      WidgetPlaat(sleutel: 'c', titel: 'C'), WidgetPlaat(sleutel: 'd', titel: 'D'),
    ],
  );

  MiniOpmaak opmaak(MiniVorm v, bool groot, {WidgetStand? st, bool om = false, bool leeg = false, int plek = 80}) =>
      miniOpmaak(
        MiniInhoud(
          vorm: v,
          groot: groot,
          stand: st ?? stand(),
          om: om,
          leeg: leeg,
          plek: Duration(seconds: plek),
        ),
      );

  final alle = [
    for (final v in MiniVorm.values)
      for (final groot in [false, true]) (v, groot),
  ];

  test('elke vorm heeft de knoppen die Saber koos', () {
    for (final (v, groot) in alle) {
      final ids = opmaak(v, groot).knoppen.map((k) => k.id).toSet();
      expect(ids, containsAll(['vorige', 'speel', 'volgende', 'open', 'omdraaien']), reason: '$v $groot');
      expect(
        ids.contains('volume') || ids.contains('zachter'),
        v != MiniVorm.balk || groot,
        reason: '$v $groot: volume',
      );
      if (groot) expect(ids, contains('shuffle'), reason: '$v');
      if (groot) expect(ids, contains('herhaal'), reason: '$v');
      if (groot) expect(ids, contains('hart'), reason: '$v');
    }
    expect(opmaak(MiniVorm.hoes, true).knoppen.map((k) => k.id), containsAll(['zones', 'radio', 'spoel']));
    expect(opmaak(MiniVorm.balk, true).knoppen.where((k) => k.id == 'straks').map((k) => k.args['plek']), [4, 5, 6]);
  });

  test('elke knop ligt helemaal in het venster en binnen zijn vorm', () {
    for (final (v, groot) in alle) {
      for (final leeg in [false, true]) {
        final o = opmaak(v, groot, leeg: leeg);
        for (final k in o.knoppen) {
          expect((Offset.zero & o.maat).contains(k.vak.center), isTrue, reason: '$v $groot ${k.id}');
          if (k.id == 'omdraaien') continue;
          expect(
            o.vorm.any((r) => r.outerRect.inflate(1).contains(k.vak.center)),
            isTrue,
            reason: '$v $groot leeg=$leeg ${k.id}: buiten de vorm klik je op wat eronder ligt',
          );
        }
      }
    }
  });

  test('knoppen liggen niet over elkaar', () {
    for (final (v, groot) in alle) {
      final k = opmaak(v, groot).knoppen.where((k) => !const {'omdraaien', 'spoel', 'volume'}.contains(k.id)).toList();
      for (var a = 0; a < k.length; a++) {
        for (var b = a + 1; b < k.length; b++) {
          final samen = k[a].vak.intersect(k[b].vak);
          final raakt = samen.width > 1 && samen.height > 1;
          expect(raakt, isFalse, reason: '$v $groot: ${k[a].id} en ${k[b].id}');
        }
      }
    }
  });

  test('een speaker zonder volume: geen knoppen die iets anders zouden regelen', () {
    for (final (v, groot) in alle) {
      final ids = opmaak(v, groot, st: stand(volume: null)).knoppen.map((k) => k.id);
      expect(ids.where((i) => const {'volume', 'zachter', 'harder'}.contains(i)), isEmpty, reason: '$v $groot');
    }
  });

  test('een nummer buiten de bibliotheek heeft geen hartje', () {
    for (final (v, _) in alle) {
      expect(opmaak(v, true, st: stand(hart: null)).knoppen.map((k) => k.id), isNot(contains('hart')), reason: '$v');
    }
  });

  test('de schuif: van stil tot voluit, en de boog loopt van onder naar boven', () {
    for (final (v, groot) in alle) {
      final o = opmaak(v, groot);
      final schuif = o.knoppen.where((k) => k.id == 'volume').toList();
      if (schuif.isEmpty) continue;
      if (v == MiniVorm.zwevend && groot) {
        double w(double hoek) {
          final m = const Offset(172 + kMiniRand, 150 + kMiniKop);
          return schuif.first.waarde!(m + Offset.fromDirection(hoek * 3.14159265 / 180, 142));
        }

        expect(w(50), closeTo(0, .01));
        expect(w(0), closeTo(.5, .01));
        expect(w(-50), closeTo(1, .01));
        expect(w(80), 0, reason: 'voorbij het einde blijft het einde');
      } else {
        final k = schuif.single;
        expect(k.waarde!(k.vak.centerLeft), 0);
        expect(k.waarde!(k.vak.centerRight), 1);
        expect(k.waarde!(k.vak.center), closeTo(.5, .01));
      }
    }
  });

  test('de tijd loopt: alleen de tijdlaag verandert', () {
    for (final (v, groot) in alle) {
      Map<int, Object> sleutels(int plek) => {for (final l in opmaak(v, groot, plek: plek).lagen) l.z: l.sleutel};
      final a = sleutels(80), b = sleutels(95);
      final anders = [
        for (final z in a.keys)
          if (a[z] != b[z]) z,
      ];
      expect(anders, everyElement(isIn([kLaagTijd, kLaagVoortgang])), reason: '$v $groot');
    }
  });

  test('een ander volume raakt de cd en de achtergrond niet aan', () {
    for (final (v, groot) in alle) {
      Map<int, Object> sleutels(int vol) => {
        for (final l in opmaak(v, groot, st: stand(volume: vol)).lagen) l.z: l.sleutel,
      };
      final a = sleutels(40), b = sleutels(50);
      expect(
        [
          for (final z in a.keys)
            if (a[z] != b[z]) z,
        ],
        anyOf(equals([kLaagBoven]), isEmpty),
        reason: '$v $groot',
      );
    }
  });

  test('omgedraaid: de cd is weg en de achterkant is er; bij Uit de hoes draait de hoes', () {
    for (final (v, groot) in alle) {
      final voor = {for (final l in opmaak(v, groot).lagen) l.z: l.zicht},
          om = {for (final l in opmaak(v, groot, om: true).lagen) l.z: l.zicht};
      expect(voor[kLaagSchijf], isTrue);
      expect(voor[kLaagAchter], isFalse);
      expect(om[kLaagAchter], isTrue, reason: '$v $groot');
      if (v == MiniVorm.hoes) {
        expect(om[kLaagKaart], isFalse);
      } else {
        expect(om[kLaagSchijf], isFalse);
      }
    }
  });

  test('gepauzeerd zit de cd van "Uit de hoes" achter de hoes', () {
    double links(bool speelt) =>
        opmaak(MiniVorm.hoes, false, st: stand(speelt: speelt)).lagen.firstWhere((l) => l.z == kLaagSchijf).vak.left;
    expect(links(true) - links(false), greaterThan(40));
  });

  test('kleuren: wit blijft leesbaar, ook bij een witte, een gele en een zwart-witte hoes', () {
    double contrast(Color c) => 1.05 / (c.computeLuminance() + .05);
    for (final kl in [
      MiniKleuren.geen,
      MiniKleuren.uit(const [Color(0xFFFFF200), Color(0xFFFFFFFF)]),
      MiniKleuren.uit(const [], grijs: const Color(0xFFE8E8E8)),
      MiniKleuren.uit(const [Color(0xFF101010)]),
    ]) {
      expect(kl.vlek, hasLength(4));
      expect(contrast(kl.vol), greaterThan(4.5));
      expect(kl.accent.computeLuminance(), greaterThan(.5));
    }
  });

  test('het schermpje: accenten eraf, en een teken dat het niet kent valt niet om', () {
    expect(lcdTekst('Beyoncé – Déjà Vu…'), 'Beyonce - Deja Vu...');
    final c = Canvas(ui.PictureRecorder());
    tekenLcd(c, 'محمد', const Rect.fromLTWH(0, 0, 80, 10), const Color(0xFF000000), 'Inter');
    tekenLcd(c, '', const Rect.fromLTWH(0, 0, 80, 10), const Color(0xFF000000), 'Inter');
  });

  test('het kleine schermpje: titel, artiest en speaker elk op hun eigen regel, en de speaker past', () {
    expect(lcdRegels(stand(waar: 'Tv in woonkamer')), ('Zomeravond', 'Debrid Music', 'Tv in woonkamer'));
    expect(lcdRegels(stand()), ('Zomeravond', 'Debrid Music', ''));
    // Een melding krijgt de plaats van de titel, met het nummer eronder.
    expect(lcdRegels(stand(waar: 'Keuken', fout: 'Pc niet bereikbaar')), (
      'Pc niet bereikbaar',
      'Zomeravond',
      'Keuken',
    ));
    expect(lcdPassend('Tv in woonkamer', 80, 10).$1, 'Tv in woonkamer');
    expect(lcdPassend('Een speaker met een heel lange naam', 80, 10).$1, endsWith('..'));
  });

  test('elk icoon is te lezen en blijft in zijn vak', () {
    for (final d in ['M4 12V9.5A3.5 3.5 0 0 1 7.5 6H20', 'M3 7h3.5c2 0 3 1 4 2.5l3 5c1 1.5 2 2.5 4 2.5H21']) {
      expect(padUit(d).getBounds().isEmpty, isFalse);
    }
    expect(padUit('M12 20S3.5 15 3.5 9.2A4.7 4.7 0 0 1 12 6.5').getBounds().left, closeTo(3.5, .3));
    for (final naam in miniIconen) {
      tekenMiniIcoon(Canvas(ui.PictureRecorder()), naam, const Rect.fromLTWH(0, 0, 24, 24), const Color(0xFFFFFFFF));
    }
  });

  test('mmss', () {
    expect(mmss(const Duration(seconds: 5)), '0:05');
    expect(mmss(const Duration(minutes: 63, seconds: 7)), '1:03:07');
  });

  testWidgets('plaatjes om te bekijken', (tester) async {
    final uit = Platform.environment['MINI_UIT'];
    if (uit == null) return;
    await tester.runAsync(() async {
      final font = FontLoader('Inter');
      for (final f in Directory('fonts').listSync().whereType<File>()) {
        if (RegExp(r'Inter.*\.ttf$').hasMatch(f.path)) {
          font.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
        }
      }
      await font.load();
      final cons = FontLoader('Consolas')
        ..addFont(File('C:/Windows/Fonts/consolab.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
      await cons.load();
      Future<ui.Image> beeld(String pad) async =>
          (await (await ui.instantiateImageCodec(await File(pad).readAsBytes())).getNextFrame()).image;
      final hoes = await beeld(Platform.environment['MINI_HOES']!);
      final kl = MiniKleuren.uit(const [Color(0xFFF08A4B), Color(0xFF7A2B5E), Color(0xFF3B1E5B), Color(0xFFC24B57)]);
      const s = 2.0;
      Future<void> foto(String naam, MiniInhoud i) async {
        final o = miniOpmaak(i), r = ui.PictureRecorder(), c = Canvas(r)..scale(s);
        c.drawRect(Offset.zero & o.maat, Paint()..color = const Color(0xFF5B7086));
        for (final l in o.lagen) {
          if (!l.zicht && l.z != kLaagKop) continue;
          c.save();
          if (l.klem != null) c.clipRRect(l.klem!);
          c.clipRect(l.vak);
          l.teken(c);
          c.restore();
        }
        final b = await r.endRecording().toImage((o.maat.width * s).round(), (o.maat.height * s).round());
        await File(
          '$uit/$naam.png',
        ).writeAsBytes((await b.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }

      for (final (v, groot) in alle) {
        MiniInhoud i(WidgetStand st, {bool om = false, bool leeg = false}) => MiniInhoud(
          vorm: v,
          groot: groot,
          stand: st,
          kleuren: kl,
          hoes: hoes,
          om: om,
          leeg: leeg,
          plek: const Duration(seconds: 83),
        );
        final n = '${v.index}${groot ? 'g' : 'k'}';
        await foto('${n}_1', i(stand(herhaal: RepeatMode.off, waar: 'Woonkamer')));
        await foto(
          '${n}_2',
          i(
            stand(
              titel: 'Everything I Do (I Do It for You) - Remastered',
              artiest: 'Bryan Adams & The London Orchestra',
              waar: 'Sonos Woonkamer',
              vinyl: true,
              speelt: false,
            ),
            om: true,
          ),
        );
        await foto('${n}_3', i(stand(), leeg: true));
      }
    });
  });
}
