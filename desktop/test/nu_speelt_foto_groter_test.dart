/// De ronde artiestfoto op Nu speelt: "Nog groter", op elk scherm (Saber, 16-12-2026: "1 nog groter"), met de foto en
/// het logo op één hoogte ("2.ja").
///
/// Op het echte speelscherm gemeten, per toestel.
library;

import 'dart:typed_data';

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/main.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

const _kop = ValueKey('np-kop-met-foto');
const _leeuw = 'Elton John, Tim Rice, Hans Zimmer';

/// Een logo van 400 × 160 waarvan alleen de rijen [van] tot [tot] gevuld zijn: de rest is doorzichtig, zoals het
/// bestand van Live, met lege ruimte bovenin.
Uint8List _logo({required int van, required int tot}) {
  final b = img.Image(width: 400, height: 160, numChannels: 4);
  for (var y = van; y < tot; y++) {
    for (var x = 20; x < 380; x++) {
      b.setPixelRgba(x, y, 200, 20 + x % 200, y, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(b));
}

void main() {
  setUpAll(laadLetters);
  setUp(() {
    CoverEnricher.vergeetArtiestGelezenVoorToets();
    zetArtiesten(['Live', _leeuw, 'Elton John', 'Tim Rice', 'Hans Zimmer', 'Adele']);
  });

  group('hoe groot', () {
    for (final (s, maat) in [
      (Scherm.gsm, 64.0),
      (Scherm.gsmSmal, 64.0),
      (Scherm.ipadStaand, 64.0),
      (Scherm.gsmLiggend, 52.0),
      (Scherm.ipadLiggend, 52.0),
      (Scherm.mac, 52.0),
      (Scherm.pc, 52.0),
      (Scherm.shield, 42.0),
    ]) {
      testWidgets('${s.naam}: $maat punten', (t) async {
        await toonOp(t, s, kind: const NowPlayingScreen());
        expect(t.takeException(), isNull, reason: 'alles past nog');
        expect(t.getSize(find.byType(ArtiestRondjes)), Size(maat, maat));
        await ruimSchermOp(t);
      });
    }
  });

  group('drie artiesten op een gsm', () {
    for (final s in [Scherm.gsm, Scherm.gsmSmal]) {
      testWidgets('${s.naam}: de kop blijft van de rand, en geen naam wordt afgekapt', (t) async {
        await toonOp(t, s, kind: const NowPlayingScreen(), track: nummer(titel: 'Circle of Life', artiest: _leeuw));
        expect(t.takeException(), isNull);
        final kop = t.getRect(find.byKey(_kop));
        expect(kop.left, greaterThanOrEqualTo(15), reason: 'niet van rand tot rand');
        expect(kop.right, lessThanOrEqualTo(s.maat.width - 15));
        final naam = find.descendant(of: find.byType(ArtiestKop), matching: find.byType(Text));
        expect(t.widget<Text>(naam).data!.replaceAll('\u00a0', ' '), _leeuw);
        final p = t.renderObject<RenderParagraph>(find.descendant(of: naam, matching: find.byType(RichText)));
        expect(p.didExceedMaxLines, isFalse, reason: 'Hans Zimmer hoort er ook bij');
        for (final n in const ['Elton\u00a0John', 'Tim\u00a0Rice', 'Hans\u00a0Zimmer']) {
          final van = t.widget<Text>(naam).data!.indexOf(n);
          expect(van, greaterThanOrEqualTo(0));
          final vakken = p.getBoxesForSelection(TextSelection(baseOffset: van, extentOffset: van + n.length));
          expect({for (final v in vakken) v.top.round()}, hasLength(1), reason: '$n staat op één regel');
        }
        expect(kop.height, lessThanOrEqualTo(70), reason: 'de kop groeit er niet door');
        await ruimSchermOp(t);
      });
    }
  });

  testWidgets('één naam blijft zo groot als hij was', (t) async {
    await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen(), track: nummer(artiest: 'Adele'));
    final naam = find.descendant(of: find.byType(ArtiestKop), matching: find.text('Adele'));
    expect(t.widget<Text>(naam).style!.fontSize, 22);
    await ruimSchermOp(t);
  });

  group('foto en logo op één hoogte', () {
    /// Het midden van wat je van het logo ziet, op het scherm.
    double zichtbaar(WidgetTester t, double deel) {
      final r = t.getRect(find.descendant(of: find.byType(ArtiestKop), matching: find.byType(Image)));
      return r.top + r.height * deel;
    }

    for (final (naam, van, tot) in [
      ('leeg bovenin (Live)', 60, 160),
      ('leeg onderin', 0, 90),
      ('mooi gevuld', 0, 160),
    ]) {
      testWidgets(naam, (t) async {
        // Elk een eigen naam: de app onthoudt per artiest een vraag die nog loopt, ook over een toets heen.
        zetArtiesten([naam], logos: {naam: _logo(van: van, tot: tot)});
        await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen(), track: nummer(artiest: naam), rondes: 24);
        final foto = t.getRect(find.byType(ArtiestRondjes));
        expect(zichtbaar(t, (van + tot) / 2 / 160), closeTo(foto.center.dy, 1.5));
        await ruimSchermOp(t);
      });
    }

    testWidgets('naast elkaar (pc) staat er geen foto naast het logo: daar blijft het waar het stond', (t) async {
      zetArtiesten(['Op de pc'], logos: {'Op de pc': _logo(van: 60, tot: 160)});
      await toonOp(t, Scherm.pc, kind: const NowPlayingScreen(), track: nummer(artiest: 'Op de pc'), rondes: 24);
      final vak = t.getRect(find.byType(ArtiestKop));
      final beeld = t.getRect(find.descendant(of: find.byType(ArtiestKop), matching: find.byType(Image)));
      expect(beeld.top, closeTo(vak.top, .5));
      await ruimSchermOp(t);
    });
  });
}
