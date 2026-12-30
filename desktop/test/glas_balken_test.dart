// De minispeler en de onderbalk als glas óver de pagina's (Saber, 16-10-2026: "Minispeler en onderbalk"
// van glas, de inhoud schuift eronder door). De pagina's krijgen de hoogte van de balken als extra
// ondermarge, boven de navigator, en elke lijst met een eigen marge telt die mee (onderOp).
import 'dart:io';

import 'package:debridmusic/main.dart' show kGlasBalkenHoogte, metGlasBalken, onderOp, balkOpGlas, onderwegVanDeApp;
import 'package:debridmusic/onderweg.dart';
import 'package:debridmusic/ui/onderweg_strook.dart' show strookHoogte;
import 'package:debridmusic/ui/glas.dart';
import 'package:debridmusic/ui/vlak.dart' show balkKleur;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(GlasKwaliteit.vergeet);

  test('de balken samen: minispeler 52 en onderbalk 48', () {
    expect(kGlasBalkenHoogte, 100);
  });

  testWidgets('de pagina krijgt de balken als ondermarge, bovenop de systeembalk', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    double? onder;
    late EdgeInsets lijst;
    await t.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(384, 800), padding: EdgeInsets.only(bottom: 24)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) => metGlasBalken(
            context,
            glas: true,
            balken: const SizedBox(height: 124, child: Placeholder()),
            pagina: Builder(builder: (context) {
              onder = MediaQuery.paddingOf(context).bottom;
              lijst = onderOp(context, const EdgeInsets.only(bottom: 32));
              return const SizedBox.expand();
            }),
          ),
        ),
      ),
    ));
    expect(onder, 24 + kGlasBalkenHoogte);
    expect(lijst.bottom, 32 + 24 + kGlasBalkenHoogte, reason: 'een lijst met een eigen marge telt hem mee');
    // De balken liggen onderaan, óver de pagina.
    expect(t.getRect(find.byType(Placeholder)).bottom, 800);
  });

  testWidgets('staat de strook "komt eraan" boven de speler, dan ligt het laatste van een lijst daar ook boven',
      (t) async {
    double? onder;
    await t.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(384, 800)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) => metGlasBalken(
            context,
            glas: true,
            balken: const SizedBox(height: 124),
            pagina: Builder(builder: (context) {
              onder = MediaQuery.paddingOf(context).bottom;
              return const SizedBox.expand();
            }),
          ),
        ),
      ),
    ));
    expect(onder, kGlasBalkenHoogte);
    final n = onderwegVanDeApp.begin(
        titel: 'Alane',
        artiest: 'Wes',
        keuze: TikKeuze.hierna,
        stand: () => (speelt: true, uitgespeeld: false, keuzes: 0));
    await t.pump();
    expect(onder, kGlasBalkenHoogte + strookHoogte);
    onderwegVanDeApp.weg(n);
    await t.pump();
    expect(onder, kGlasBalkenHoogte);
  });

  testWidgets('zonder glas (tv, toetsenbord, breed scherm) verandert er niets', (t) async {
    double? onder;
    await t.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(384, 800), padding: EdgeInsets.only(bottom: 24)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) => metGlasBalken(
            context,
            glas: false,
            balken: const Placeholder(),
            pagina: Builder(builder: (context) {
              onder = MediaQuery.paddingOf(context).bottom;
              return const SizedBox.expand();
            }),
          ),
        ),
      ),
    ));
    expect(onder, 24);
    expect(find.byType(Placeholder), findsNothing);
  });

  test('op glas doorschijnend, plat glas dicht', () {
    GlasKwaliteit.stand.value = GlasStand.mat;
    expect(balkOpGlas(0xFFCC2222).a, closeTo(kGlasDekking, .01));
    expect(kGlasDekking, greaterThanOrEqualTo(.8), reason: 'Saber, 16-10-2026: "alles is veel te transparant" (bij 58 %)');
    GlasKwaliteit.stand.value = GlasStand.plat;
    expect(balkOpGlas(0xFFCC2222), balkKleur(0xFFCC2222));
  });

  test('de spelerbalk op glas volgt een wissel van de glasstand, ook als const in de glasbalken', () {
    // Gsm, 18-10-2026: de bewaker zette het glas plat, de vervaging ging weg, en de minispeler bleef
    // doorschijnend — de tekst van de albumpagina las je dwars door "Michael Jackson".
    final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final begin = main.indexOf('class PlayerBar extends StatelessWidget {');
    final bouw = main.indexOf('  Widget _bouw(BuildContext context) {', begin);
    expect(bouw, greaterThan(begin));
    final lijf = main.substring(begin, bouw);
    expect(lijf, contains('if (opGlas) {'));
    expect(lijf, contains('valueListenable: GlasKwaliteit.stand, builder: (context, _, __) => _bouw(context));'));
  });

  test('aangesloten: op een gsm staand de twee balken, op een breed scherm de spelerbalk, en elke lijst telt mee', () {
    final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(main, contains('final glasBalken = isCompact(context) && !isTv && MediaQuery.viewInsetsOf(context).bottom == 0;'));
    // Sinds 17-10-2026 ook de brede spelerbalk van glas op pc, Mac en iPad ("balk, maar van glas").
    expect(main, contains('final glasSpeler = !isTv && !isCompact(context);'));
    expect(main, contains('child: metGlasBalken(\n                context,\n                glas: glasBalken || glasSpeler,'));
    expect(main, contains('if (MediaQuery.viewInsetsOf(context).bottom == 0 && !glasBalken && !glasSpeler) ...['));
    expect(main, contains('child: RepaintBoundary(child: PlayerBar(opGlas: true)),'));
    expect(main, contains('PlayerBar(metSysteeminzet: false, opGlas: true)'));
    // Twintig lijsten en pagina's onder de schil (geteld op 16-10-2026): zestien met onderOp, drie
    // met een laatste SizedBox, en de afspeellijst die zijn marge zelf uitrekent.
    expect('onderOp(context,'.allMatches(main).length, greaterThanOrEqualTo(16));
    // Sinds 30-12-2026 rekent de artiestpagina het zelf uit: wie een liedje zoekt, krijgt er ruimte bij ([_paginaEinde]).
    expect('SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)'.allMatches(main).length, 2);
    expect(main, contains('final gewoon = 24 + MediaQuery.paddingOf(context).bottom;'));
    expect(main, contains('20, 12 + MediaQuery.paddingOf(context).bottom),'));
    // Het radioblad opent over de balken heen.
    final r = main.indexOf('Future<void> toonRadioUitZin(BuildContext context, {bool inspreken = false}) async {');
    expect(main.substring(r, r + 400), contains('useRootNavigator: true,'));
  });
}
