import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/artiestfoto_bronnen.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/lan/client.dart' show RemoteException;
import 'package:debridmusic/library.dart';
import 'package:debridmusic/ui/foto_kiezen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// "Foto kiezen" (Saber, 19-12-2026).
Uint8List foto(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h), quality: 40));

const wie = 'Pat Krimson';
const groot = 'https://wiki.be/groot.jpg', app = 'https://audiodb.be/app.jpg', klein = 'https://discogs.be/klein.jpg';
const onbekend = 'https://discogs.be/onbekend.jpg', nieuw = 'https://site.be/nieuw.jpg', dood = 'https://site.be/dood.jpg';

class _Weigert extends LibraryStore {
  @override
  Future<void> zetArtiestVak(String artist, Map<String, String> vak) async =>
      throw const RemoteException('De pc is niet bereikbaar.');
}

void main() {
  late Directory map;
  late LibraryStore lib;
  final web = <String, Uint8List>{};
  final vroeger = FotoKast.vanWeb;

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_kiezen_');
    lib = LibraryStore()..configDirOverride = map.path;
    web
      ..clear()
      ..addAll({
        groot: foto(2000, 2100),
        app: foto(1920, 1080),
        klein: foto(300, 400),
        onbekend: foto(1600, 2000),
        nieuw: foto(2357, 2560),
      });
    FotoKast.vanWeb = (u) async => web[u];
    artiestFotoHaler = ArtiestFotoHaler(kast: lib.fotoKast);
  });
  tearDown(() {
    FotoKast.vanWeb = vroeger;
    artiestFotoHaler = ArtiestFotoHaler();
    try {
      map.deleteSync(recursive: true);
    } catch (_) {/* Windows houdt soms nog iets vast */}
  });

  Future<void> rust(WidgetTester t, [int keer = 4]) async {
    for (var i = 0; i < keer; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<List<String>> open(WidgetTester t,
      {Size scherm = const Size(1280, 900), GevondenFoto? google, GevondenFoto? toestel, String? teller,
      List<FotoKandidaat>? fotos}) async {
    final gezocht = <String>[];
    t.view.physicalSize = scherm;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider<LibraryStore>.value(
      value: lib,
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showDialog<bool>(
                context: c,
                builder: (_) => FotoKiezen(
                  artiest: wie,
                  teller: teller,
                  bronnen: (_) => Stream.value(fotos ??
                      const [
                        FotoKandidaat(klein, 300, 400),
                        FotoKandidaat(app, 1920, 1080, voorrang: 0),
                        FotoKandidaat(groot, 2000, 2100),
                        FotoKandidaat(onbekend, 0, 0),
                      ]),
                  zoek: (_, woorden) async {
                    gezocht.add(woorden);
                    return google;
                  },
                  vanToestel: () async => toestel,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await rust(t);
    return gezocht;
  }

  Finder tegel(String u) => find.byKey(ValueKey('foto-$u'));
  Finder op(String k) => find.byKey(ValueKey(k));
  Future<void> tik(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await rust(t);
  }

  Future<void> dicht(WidgetTester t) async {
    for (var i = 0; i < 40 && find.byType(FotoKiezen).evaluate().isNotEmpty; i++) {
      await rust(t, 1);
    }
    expect(find.byType(FotoKiezen), findsNothing);
  }

  /// Wacht tot er naar het gezicht gekeken is, en bewaar.
  Future<void> bewaar(WidgetTester t) async {
    bool aan() => t.widget<FilledButton>(op('kop-opslaan')).onPressed != null;
    for (var i = 0; i < 40 && !aan(); i++) {
      await rust(t, 1);
    }
    expect(aan(), isTrue);
    await tik(t, op('kop-opslaan'));
    await dicht(t);
  }

  Future<void> naar(WidgetTester t, Finder f) =>
      t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);

  testWidgets('DE KERN: zoeken op Google, bekijken op elk scherm, bewaren, en hij staat op de pc', (t) async {
    final gezocht = await open(t, google: (adres: nieuw, bytes: web[nieuw]!));
    await tik(t, op('foto-google'));
    expect(gezocht, ['Pat Krimson']);
    expect(find.textContaining('2357 × 2560', findRichText: true), findsOneWidget);
    await bewaar(t);
    expect(lib.chosenArtistArt(wie, kSoortLiggend), nieuw);
    expect(find.byType(FotoKiezen), findsNothing, reason: 'klaar: je ziet meteen het resultaat');
    expect(find.textContaining('op al je toestellen'), findsOneWidget);
    expect(await t.runAsync(() => lib.fotoKast().lees(fotoHash(nieuw))), web[nieuw], reason: 'het origineel, onverkleind');
  });

  testWidgets('onder elke foto staat de maat en een oordeel, de scherpste eerst, de kleine verborgen', (t) async {
    await open(t);
    expect(tegel(klein), findsNothing);
    expect(tegel(app), findsNothing, reason: 'die staat al bovenaan als de foto van nu');
    expect(find.text('De app koos deze foto zelf.'), findsOneWidget);
    expect(t.getTopLeft(tegel(groot)).dx, lessThan(t.getTopLeft(tegel(onbekend)).dx));
    expect(find.textContaining('1600 × 2000', findRichText: true), findsOneWidget, reason: 'zelf gemeten');
    expect(find.textContaining('Haarscherp', findRichText: true), findsWidgets);
    await naar(t, op('foto-alles'));
    expect(find.text('Alles tonen (1 te klein)'), findsOneWidget);
    await tik(t, op('foto-alles'));
    await naar(t, tegel(klein));
    expect(find.textContaining('Te klein', findRichText: true), findsOneWidget);
    await tik(t, tegel(klein));
    expect(op('kop-opslaan'), findsOneWidget, reason: 'toch kiezen mag');
  });

  testWidgets('een foto die eerst niet komt, heeft een knop om het opnieuw te vragen', (t) async {
    final later = web.remove(groot)!;
    await open(t);
    final knop = find.descendant(of: tegel(groot), matching: find.byKey(const ValueKey('opnieuw-$groot')));
    expect(knop, findsOneWidget, reason: 'geen leeg vak');
    expect(find.descendant(of: tegel(groot), matching: find.byType(Image)), findsNothing);
    web[groot] = later;
    await tik(t, knop);
    expect(knop, findsNothing);
    expect(find.descendant(of: tegel(groot), matching: find.byType(Image)), findsOneWidget);
    expect(op('kop-opslaan'), findsNothing, reason: 'de voorvertoning ging niet open');
  });

  testWidgets('onder een foto staat zijn echte maat, niet wat de bron erover zegt', (t) async {
    web[groot] = foto(1400, 1500);
    await open(t);
    expect(find.descendant(of: tegel(groot), matching: find.textContaining('1400 × 1500')), findsOneWidget);
    expect(find.descendant(of: tegel(groot), matching: find.textContaining('2000')), findsNothing);
  });

  testWidgets('verwijderen vraagt het elke keer: een andere foto', (t) async {
    await t.runAsync(() => lib.zetArtiestVak(wie, metFoto(const {}, nieuw)));
    await open(t);
    await tik(t, op('nu-verwijder-alle'));
    expect(find.text('Foto verwijderen'), findsOneWidget);
    await tik(t, op('verwijder-andere'));
    await dicht(t);
    expect(lib.chosenArtistArt(wie, kSoortLiggend), groot, reason: 'de scherpste die overblijft');
    expect(nooitMeer(lib.artiestVak(wie)), {nieuw});
    expect(eerdereFotos(lib.artiestVak(wie)), [nieuw]);
  });

  testWidgets('verwijderen: geen foto, ook als de app hem zelf vond, en weer terug', (t) async {
    await open(t);
    await tik(t, op('nu-verwijder-alle'));
    await tik(t, op('verwijder-geen'));
    await dicht(t);
    expect(heeftGeenFoto(lib.artiestVak(wie)), isTrue);
    expect(find.byType(FotoKiezen), findsNothing);
    expect(nooitMeer(lib.artiestVak(wie)), {app});

    await open(t);
    expect(find.text('Geen foto'), findsOneWidget);
    await naar(t, tegel(app));
    await tik(t, tegel(app));
    await bewaar(t);
    expect(heeftGeenFoto(lib.artiestVak(wie)), isFalse);
    expect(lib.chosenArtistArt(wie, kSoortLiggend), app);
    expect(nooitMeer(lib.artiestVak(wie)), isEmpty);
  });

  testWidgets('annuleren verandert niets', (t) async {
    await open(t);
    await tik(t, op('nu-verwijder-alle'));
    await tik(t, find.text('Annuleren'));
    await tik(t, tegel(groot));
    await tik(t, find.text('Andere foto'));
    expect(lib.artiestVak(wie), isEmpty);
    expect(find.byType(FotoKiezen), findsOneWidget);
  });

  testWidgets('weigert de pc, dan blijft het venster open en zegt het waarom', (t) async {
    lib.dispose();
    lib = _Weigert()..configDirOverride = map.path;
    artiestFotoHaler = ArtiestFotoHaler(kast: lib.fotoKast);
    await open(t);
    await tik(t, op('nu-verwijder-alle'));
    await tik(t, op('verwijder-geen'));
    expect(find.byType(FotoKiezen), findsOneWidget);
    expect(t.widget<Text>(op('foto-fout')).data, contains('De pc is niet bereikbaar'));
    expect(op('foto-google'), findsOneWidget);
  });

  testWidgets('laat de app kiezen', (t) async {
    await t.runAsync(() => lib.zetArtiestVak(wie, metFoto(const {}, nieuw)));
    await open(t);
    await naar(t, op('foto-app-kiest'));
    await tik(t, op('foto-app-kiest'));
    await dicht(t);
    expect(gekozenFotos(lib.artiestVak(wie)), isEmpty);
  });

  testWidgets('een foto van je toestel gaat naar de pc, niet naar een site', (t) async {
    final b = foto(3000, 2000);
    final adres = eigenFotoAdres('c' * 40);
    await open(t, toestel: (adres: adres, bytes: b));
    await naar(t, op('foto-toestel'));
    await tik(t, op('foto-toestel'));
    await bewaar(t);
    expect(lib.chosenArtistArt(wie, kSoortLiggend), adres);
    expect(await t.runAsync(() => lib.fotoKast().lees(fotoHash(adres))), b);
  });

  testWidgets('een dode link zegt het, en een miniatuur ook', (t) async {
    await open(t);
    await naar(t, op('foto-link'));
    await tik(t, op('foto-link'));
    await naar(t, op('foto-adres'));
    await t.enterText(op('foto-adres'), dood);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await rust(t);
    expect(find.text('Deze foto is niet op te halen. Kies een andere.'), findsOneWidget);
    await t.enterText(op('foto-adres'), 'data:image/jpeg;base64,/9j/');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await rust(t);
    expect(t.widget<Text>(op('foto-fout')).data, contains('miniatuur'));
    expect(lib.artiestVak(wie), isEmpty);
  });

  testWidgets('twee foto\'s: elk met zijn plek, en bijstellen raakt alleen die', (t) async {
    await t.runAsync(() async {
      await lib.fotoKast().bewaar(fotoHash(nieuw), web[nieuw]!);
      await lib.fotoKast().bewaar(fotoHash(groot), web[groot]!);
      await lib.zetArtiestVak(wie, metFoto(metFoto(const {}, nieuw), groot, plek: Fotoplek.staand));
    });
    await open(t);
    expect(find.text('Pc · Mac · tv · Rondje'), findsOneWidget);
    expect(find.text('Gsm · iPad rechtop'), findsOneWidget);
    await tik(t, op('nu-bijstellen-staand'));
    await tik(t, op('kop-groter'));
    await tik(t, op('kop-opslaan'));
    final v = lib.artiestVak(wie);
    expect(v[kSoortLiggend], nieuw);
    expect(v[kSoortStaand], groot);
    expect(KopInstelling.lees(v['kop_gsm'])!.zoom, closeTo(1.1, .001));
    expect(v['kop_pc'], isNull);
  });

  for (final (naam, maat) in const [
    ('gsm', Size(411, 890)),
    ('gsm liggend', Size(890, 411)),
    ('iPad staand', Size(834, 1194)),
    ('iPad liggend', Size(1194, 834)),
    ('pc', Size(2560, 1350)),
  ]) {
    testWidgets('past op $naam, met alles erin', (t) async {
      await t.runAsync(() => lib.zetArtiestVak(wie, metFoto(metFoto(const {}, nieuw), groot)));
      await open(t, scherm: maat, teller: '3 van 46');
      for (final k in ['nu-verwijder-alle', 'foto-google', 'foto-alles', 'foto-link']) {
        await naar(t, op(k));
        expect(op(k), findsOneWidget, reason: k);
      }
      expect(op('foto-overslaan'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('de zoekwoorden', () {
    expect(zoekwoorden('Pat Krimson'), 'Pat Krimson');
    expect(zoekwoorden('Wes'), 'Wes music artist');
    expect(zoekwoorden('Wes', liedje: 'Alane'), 'Wes Alane singer');
    expect(
        bekendsteLiedje('Wes', const [
          (artiest: 'Wes', titel: 'Welenga'),
          (artiest: 'WES', titel: 'Alane (Radio Edit)'),
          (artiest: 'Wes', titel: 'Alane'),
          (artiest: 'Wes Nelson', titel: 'See Nobody'),
        ]),
        'Alane');
    expect(bekendsteLiedje('Gala', const []), isNull);
  });

  test('de app kiest zoals de artiestpagina, en nooit wat je weghaalde', () {
    const l = [FotoKandidaat('d', 1000, 1000, voorrang: 1), FotoKandidaat('b', 1, 1, voorrang: 0), FotoKandidaat('x', 9, 9)];
    expect(keuzeVanDeApp(l, const {})!.adres, 'b');
    expect(keuzeVanDeApp(l, const {'b'})!.adres, 'd');
    expect(keuzeVanDeApp(l, const {'b', 'd'}), isNull);
  });
}
