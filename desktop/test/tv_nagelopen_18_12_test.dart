/// Wat op 18-12-2026 op de Shield te zien was toen alle schermen met de afstandsbediening nagelopen werden, en geen
/// eigen toetsbestand heeft.
library;

import 'dart:io';

import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:debridmusic/ui/zone_icoon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  tearDown(() {
    setTvModeForTest(false);
    Thema.licht = false;
  });

  group('"Afspelen op"', () {
    test('elk soort toestel heeft zijn eigen icoon: op de tv stond een telefoon', () {
      expect({for (final s in ZoneSoort.values) zoneIcoon(s)}, hasLength(ZoneSoort.values.length));
      expect(eigenIcoon(naam: 'SHIELD', platform: 'android', tv: true), Icons.tv_rounded);
      expect(eigenIcoon(naam: 'S26 van Saber', platform: 'android', tv: false), Icons.smartphone_rounded);
      expect(eigenIcoon(naam: 'iPad van Saber', platform: 'ios', tv: false), Icons.tablet_mac_rounded);
      expect(eigenIcoon(naam: 'Mac', platform: 'macos', tv: false), Icons.laptop_mac_rounded);
    });

    test('de speakerlijst gebruikt het', () {
      expect(_bron('lib/speakers.dart'), contains('icon: eigenIcoon(naam: widget.thisDeviceName),'));
      expect(_bron('lib/speakers.dart'), isNot(contains('Icons.smartphone_rounded')));
    });
  });

  group('een rij met een schakelaar', () {
    test('op een tv blijft er ruimte tussen de markering en de tekst; elders begint de tekst aan de rand', () {
      setTvModeForTest(true);
      expect(rijRand.left, greaterThanOrEqualTo(10));
      expect(rijRand.right, greaterThanOrEqualTo(10));
      setTvModeForTest(false);
      expect(rijRand, EdgeInsets.zero);
    });

    test('elke rij gebruikt het', () {
      for (final pad in ['lib/main.dart', 'lib/dsp_scherm.dart', 'lib/luidheid_keuze.dart']) {
        expect(_bron(pad), isNot(contains('contentPadding: EdgeInsets.zero')), reason: pad);
        expect(_bron(pad), contains('contentPadding: rijRand'), reason: pad);
      }
    });
  });

  test('de lijn onder een link snijdt geen letters af: ze heeft hun kleur', () {
    for (final licht in [true, false]) {
      Thema.licht = licht;
      expect(kLinkLijn.withValues(alpha: 1), kTekst);
      expect(kLinkLijn.a, lessThan(.5), reason: 'rustig: de lijn is er, maar roept niet');
    }
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      expect(_bron(f.path), isNot(contains('decorationColor: kLijn')), reason: f.path);
    }
  });

  group('een gekozen tegel groeit, en ligt nergens over', () {
    test('onder een kop is er ruimte, en alleen op een tv', () {
      setTvModeForTest(true);
      expect(tvTegelLucht, greaterThanOrEqualTo(14));
      setTvModeForTest(false);
      expect(tvTegelLucht, 0);
    });

    test('op elke pagina met een raster onder een kop', () {
      final bron = _bron('lib/main.dart');
      expect('EdgeInsets.fromLTRB(kGoot, tvTegelLucht, kGoot, 0)'.allMatches(bron), hasLength(4));
      expect(bron, isNot(contains('padding: const EdgeInsets.symmetric(horizontal: kGoot),\n          sliver: SliverLayoutBuilder')));
    });
  });

  testWidgets('een markering boven op een gekleurd vak, en alleen op een tv', (t) async {
    Future<Color?> kleur({required bool tv, required bool aan, required bool gekozen}) async {
      setTvModeForTest(tv);
      final knoop = FocusNode();
      addTearDown(knoop.dispose);
      await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: Material(
          child: InkWell(
            focusNode: knoop,
            onTap: () {},
            child: TvMarkering(aan: aan, child: Container(width: 100, height: 40, color: Colors.red)),
          ),
        ),
      ));
      if (gekozen) knoop.requestFocus();
      await t.pump();
      final vak = find.descendant(of: find.byType(TvMarkering), matching: find.byType(DecoratedBox));
      final voor = [
        for (final d in t.widgetList<DecoratedBox>(vak))
          if (d.position == DecorationPosition.foreground) (d.decoration as BoxDecoration).color,
      ];
      return voor.isEmpty ? null : voor.single;
    }

    expect(await kleur(tv: true, aan: true, gekozen: true), kTvSelectieGlas);
    expect(await kleur(tv: true, aan: true, gekozen: false), Colors.transparent);
    expect(await kleur(tv: true, aan: false, gekozen: true), Colors.transparent);
    expect(await kleur(tv: false, aan: true, gekozen: true), isNull);
  });

  test('discografie op een tv: een gegroeide hoes raakt de kop niet, zijn jaartal de rij eronder en "Toon alle" niet', () {
    final bron = _bron('lib/main.dart');
    expect(bron, contains('double get _discoRijen => isTv ? 26 : 14;'));
    expect('mainAxisSpacing: _discoRijen,'.allMatches(bron), hasLength(3),
        reason: 'de platen, het vinyl en de platen met een gezocht liedje');
    expect('EdgeInsets.only(top: isTv ? 24 : 12)'.allMatches(bron), hasLength(2));
    expect('EdgeInsets.fromLTRB(_marge, isTv ? 8 : 0, _marge, 24)'.allMatches(bron), hasLength(2));
  });

  test('een genre op een albumpagina is een link die oplicht als je erop staat', () {
    final bron = _bron('lib/main.dart');
    final hier = bron.indexOf('StylePage(facts[i])');
    expect(hier, greaterThan(0));
    expect(bron.substring(hier - 120, hier), contains('TekstLink('));
    expect(bron.substring(hier, hier + 220), contains('tvLinkStijl('));
  });

  test('de online albumpagina loopt door tot de spelerbalk', () {
    expect(_bron('lib/main.dart'), contains('tvOverscan.copyWith(top: ruimte > 0 ? 0 : null, bottom: 0)'));
  });

  test('het vlak achter het menu vloeit weg in de pagina, zonder harde lijn', () {
    final bron = _bron('lib/main.dart');
    expect('_MeeschuivendGlas(tint: _bg, rol: _rol, uitloop: _strookUitloop)'.allMatches(bron), hasLength(4));
    expect(bron, contains('height: ruimte + _strookUitloop,'));
    expect(bron, contains('height: BalkRuimte.van(context) + _strookUitloop,'));
  });

  test('een kaart met een regel erin is een Material: anders ligt de kaart over de markering heen', () {
    final bron = _bron('lib/main.dart');
    final i = bron.indexOf('Widget _regelKaart(');
    expect(i, greaterThan(0));
    expect(bron.substring(i, i + 400), contains('Material('));
  });
}
