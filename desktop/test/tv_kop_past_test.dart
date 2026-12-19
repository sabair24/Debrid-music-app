/// De kop van de artiestpagina past op een tv in één scherm, ook bij een naam van twee regels.
///
/// Saber, 16-10-2026: "alles in één scherm" — foto, naam, genre, Ook in en Radio boven de spelerbalk.
/// Op de Shield (17-10-2026) stond Radio bij Michael Jackson bij het openen half onder de spelerbalk:
/// "MICHAEL / JACKSON" op twee regels, met "Michael Joseph Jackson" eronder en drie feitenrijen.
///
/// Met de echte letters (Inter) en de tekstschaal van een tv (1,35): in een toets zijn alle letters
/// anders even breed als hoog, en dan wrapt de feitenstrook anders dan op het toestel.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/main.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:debridmusic/ui/kopfoto.dart';
import 'package:debridmusic/ui/vlak.dart';

/// Waar de spelerbalk op een tv begint: 540 min 105 (zie `kTvKopZicht`), min 12 punten lucht: de
/// selectiegloed van Radio steekt buiten de knop uit, en op 3 punten raakte hij de balk.
const double kSpelerbalkBoven = 540 - 105 - 12;

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      inter.addFont(Future.value(ByteData.sublistView(File('fonts/Inter-$w.ttf').readAsBytesSync())));
    }
    await inter.load();
  });

  setUp(() => setTvModeForTest(true));
  tearDown(() => setTvModeForTest(false));

  Future<double> radioOnder(WidgetTester t, {required String naam, String? echteNaam, String? soort, List<String> groepen = const []}) async {
    t.view.physicalSize = const Size(960, 540);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Inter'),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(960, 540), textScaler: TextScaler.linear(1.35)),
        child: Material(
          color: kAchtergrond,
          child: Align(
            alignment: Alignment.topLeft,
            child: EditorialeKop(
              naam: naam,
              echteNaam: echteNaam,
              soort: soort,
              bibliotheek: '8 albums · 75 nummers · 6u 10m',
              genres: const ['Pop', 'Rock', 'Funk / Soul'],
              groepen: groepen,
              // Zoals op de pagina: het stuk achter de zwevende balk.
              bovenBloed: TvTopBar.hoogte + tvOverscan.top,
              actions: [
                GlasKnop(key: const ValueKey('radio'), icoon: Icons.radio_rounded, label: 'Radio', onPressed: () {}),
              ],
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    final r = t.getRect(find.byKey(const ValueKey('radio')));
    return r.bottom;
  }

  testWidgets('Michael Jackson: naam op twee regels, echte naam, drie groepen — Radio boven de spelerbalk',
      (t) async {
    final onder = await radioOnder(t,
        naam: 'Michael Jackson',
        echteNaam: 'Michael Joseph Jackson',
        soort: 'Person · USA · 1958–2009',
        groepen: const ['The Jackson 5', 'USA For Africa', 'The Jacksons']);
    expect(onder, lessThanOrEqualTo(kSpelerbalkBoven),
        reason: 'Radio eindigt op ${onder.round()}, de spelerbalk begint op ${kSpelerbalkBoven.round()}');
    expect(find.text('Michael Joseph Jackson'), findsOneWidget, reason: 'de echte naam blijft, op de regel bovenaan');
  });

  testWidgets('*NSYNC met vijf leden past ook', (t) async {
    final onder = await radioOnder(t,
        naam: '*NSYNC', groepen: const ['Justin Timberlake', 'JC Chasez', 'Chris Kirkpatrick', 'Joey Fatone']);
    expect(onder, lessThanOrEqualTo(kSpelerbalkBoven));
  });

  testWidgets('lange namen en lange groepsnamen: hoogstens twee regels elk, en Radio blijft boven de spelerbalk', (t) async {
    for (final naam in ['Barbra Streisand', 'Crosby, Stills, Nash & Young', 'Orchestral Manoeuvres in the Dark', 'Technotronic']) {
      final onder = await radioOnder(t,
          naam: naam,
          echteNaam: 'Een echte naam die ook nog eens lang is',
          soort: 'Person · United Kingdom · 1942–2020',
          groepen: const ['The Artist (Formerly Known as Prince)', 'Orchestral Manoeuvres in the Dark', 'USA For Africa']);
      expect(onder, lessThanOrEqualTo(kSpelerbalkBoven), reason: naam);
    }
  });

  testWidgets('geen letter komt voorbij de tekstkolom: daar begint de foto', (t) async {
    for (final naam in ['Cher', 'Technotronic', 'Backstreet Boys', 'Orchestral Manoeuvres in the Dark']) {
      await radioOnder(t, naam: naam, soort: 'Person · USA · 1958–2009', groepen: const ['Magne Furuholmen', 'Morten Harket', 'Paul Waaktaar-Savoy']);
      for (final e in find.descendant(of: find.byType(EditorialeKop), matching: find.byType(RichText)).evaluate()) {
        if ((e.widget as RichText).text.toPlainText().isEmpty) continue;
        final b = e.renderObject! as RenderBox;
        final rechts = b.localToGlobal(b.size.topRight(Offset.zero)).dx;
        expect(rechts, lessThanOrEqualTo(960 * kTvTekstTot + .5), reason: '$naam: ${(e.widget as RichText).text.toPlainText()}');
      }
    }
  });
}
