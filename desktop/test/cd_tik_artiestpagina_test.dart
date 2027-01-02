// "In mijn bibliotheek" op de artiestpagina, op een aanraakscherm (Saber, 02-01-2027: "het moet zijn dat als ik de cd
// 1 maal tab de cd er uit komt en dubble tab de album opent"). Met een muis en op een tv blijft alles zoals het was:
// daar komt de cd eruit bij het aanwijzen, en opent een klik meteen.
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/tv.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Een geldige PNG van één doorzichtige pixel: genoeg voor een hoes, en daarmee een schijf ernaast.
final _pixel = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
  0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54,
  0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01,
  0x0D, 0x0A, 0x2D, 0xB4,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

const _titels = ['All For You', 'The Velvet Rope', 'Together Again', 'Design Of A Decade', 'Rhythm Nation', 'Control',
  'Dream Street', 'Discipline', 'Damita Jo', 'Unbreakable', 'Number Ones', 'Janet Remixed', 'Icon', 'Live', 'Best Of', 'Demos'];

List<Album> _albums(int n) => [
      for (var i = 0; i < n; i++)
        Album(_titels[i], 'Janet Jackson', [
          for (var j = 0; j < 4; j++)
            Track(path: 'x/${_titels[i]}/$j.flac', title: 'n$j', artist: 'Janet Jackson', album: _titels[i], year: 2001 - i),
        ])
          ..embeddedCover = _pixel,
    ];

const _gsm = Size(411, 891);
const _gsmLiggend = Size(891, 411);
const _ipad = Size(1194, 834);
const _ipadStaand = Size(834, 1194);
const _balk = 90.0;

void main() {
  setUpAll(() {
    setAppDirForTest(Directory.systemTemp.createTempSync('cdtik').path);
  });

  late List<String> open;
  late ScrollController rol;

  /// De lijst in een pagina met een kop erboven en de discografie eronder, zoals op de artiestpagina.
  Future<void> bouw(WidgetTester t, Size scherm, {int n = 6, double? kop}) async {
    open = [];
    rol = ScrollController();
    addTearDown(rol.dispose);
    bureaubladVoorToets = false;
    addTearDown(() => bureaubladVoorToets = null);
    t.view.physicalSize = scherm;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
        ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
      ],
      child: MaterialApp(
        // De spelerbalk ligt over de pagina heen en staat als ruimte onderaan in MediaQuery, zoals in de schil.
        builder: (c, kind) => MediaQuery(
            data: MediaQuery.of(c).copyWith(padding: const EdgeInsets.only(bottom: _balk)), child: kind!),
        home: Scaffold(
          body: CustomScrollView(controller: rol, slivers: [
            SliverToBoxAdapter(child: SizedBox(height: kop ?? (scherm.height < 500 ? 100 : 300))),
            SliverToBoxAdapter(child: GetrapteLijst(albums: _albums(n), openen: (_, a) async => open.add(a.title))),
            const SliverToBoxAdapter(child: SizedBox(height: 1600)),
          ]),
        ),
      ),
    ));
    await t.pump();
  }

  Finder titel(String s) => find.descendant(of: find.byType(Pressable), matching: find.text(s.toUpperCase()));
  AlbumArt hoes(WidgetTester t) => t.widget<AlbumArt>(find.byType(AlbumArt));

  /// Eén tik, en dan tot alles stilstaat: de cd wacht hooguit een kwart tel op zijn scan.
  Future<void> tik(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 260));
    await t.pumpAndSettle();
  }

  /// Twee tikken zoals een vinger ze zet: op dezelfde plek van het scherm, kort na elkaar.
  Future<void> dubbeltik(WidgetTester t, Finder f) async {
    final plek = t.getCenter(f);
    await t.tapAt(plek);
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.tapAt(plek);
    await t.pump();
    await t.pump(const Duration(milliseconds: 260));
  }

  for (final (naam, scherm) in [('gsm', _gsm), ('gsm liggend', _gsmLiggend), ('iPad', _ipad), ('iPad rechtop', _ipadStaand)]) {
    group(naam, () {
      testWidgets('één tik: de cd komt uit de hoes, en het album gaat niet open', (t) async {
        await bouw(t, scherm);
        await tik(t, titel('The Velvet Rope'));
        expect(open, isEmpty, reason: 'één tik opende het album meteen');
        expect(hoes(t).album, 'The Velvet Rope');
        expect(hoes(t).uitgeschoven, isTrue);
      });

      testWidgets('twee tikken: het album gaat open, één keer', (t) async {
        await bouw(t, scherm);
        await dubbeltik(t, titel('The Velvet Rope'));
        await t.pumpAndSettle();
        expect(open, ['The Velvet Rope']);
      });

      testWidgets('ook een rustige tweede tik opent', (t) async {
        await bouw(t, scherm);
        await tik(t, titel('The Velvet Rope'));
        await tik(t, titel('The Velvet Rope'));
        expect(open, ['The Velvet Rope']);
      });

      testWidgets('tik op een andere plaat: die cd komt eruit, en er gaat niets open', (t) async {
        await bouw(t, scherm);
        await tik(t, titel('All For You'));
        await tik(t, titel('Together Again'));
        expect(open, isEmpty, reason: 'met de cd van de ene plaat eruit opende een tik op de andere meteen');
        expect(find.byType(AlbumArt), findsOneWidget, reason: 'de vorige hoes hoort weer weg te zijn');
        expect(hoes(t).album, 'Together Again');
        expect(hoes(t).uitgeschoven, isTrue);
      });

      testWidgets('tikken op de hoes of de cd zelf telt ook', (t) async {
        await bouw(t, scherm);
        await tik(t, titel('The Velvet Rope'));
        await tik(t, find.byType(AlbumArt));
        expect(open, ['The Velvet Rope']);
      });

      testWidgets('terug van het album zit de cd weer in de hoes: één tik haalt hem er opnieuw uit', (t) async {
        await bouw(t, scherm);
        await dubbeltik(t, titel('The Velvet Rope'));
        await t.pumpAndSettle();
        expect(hoes(t).uitgeschoven, isFalse);
        await tik(t, titel('The Velvet Rope'));
        expect(open, ['The Velvet Rope'], reason: 'nog één keer, niet twee');
        expect(hoes(t).uitgeschoven, isTrue);
      });

      testWidgets('de hele hoes met de cd staat daarna in beeld, ook bij de onderste plaat', (t) async {
        await bouw(t, scherm, n: 16, kop: scherm.height - 40);
        // Tot de tiende plaat laag in beeld staat.
        final f = titel(_titels[9]);
        final naar = t.getBottomLeft(f).dy - scherm.height + _balk + 12;
        expect(naar, greaterThan(0));
        rol.jumpTo(naar);
        await t.pump();
        await tik(t, f);
        final r = t.getRect(find.byType(AlbumArt));
        expect(hoes(t).album, _titels[9]);
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(scherm.height - _balk), reason: 'de cd kwam eruit waar je hem niet ziet');
        expect(t.getRect(f).top, greaterThanOrEqualTo(0), reason: 'de titel hoort in beeld te blijven');
        expect(t.takeException(), isNull);
      });
    });
  }

  for (final (naam, scherm) in [('gsm', _gsm), ('iPad rechtop', _ipadStaand)]) {
    testWidgets('$naam: in rust staat er geen hoes, en de regels staan waar ze stonden', (t) async {
      await bouw(t, scherm);
      expect(find.byType(AlbumArt), findsNothing);
      await tik(t, titel('The Velvet Rope'));
      final onder = t.getRect(titel('The Velvet Rope')).bottom;
      expect(t.getRect(find.byType(AlbumArt)).top, greaterThan(onder), reason: 'de hoes hoort onder zijn eigen titel');
      expect(t.getRect(titel('Together Again')).top, greaterThan(t.getRect(find.byType(AlbumArt)).bottom));
      expect(t.getRect(find.byType(AlbumArt)).right, lessThanOrEqualTo(scherm.width), reason: 'de cd past naast de hoes');
    });

    testWidgets('$naam: de titel onder je vinger blijft staan terwijl de vorige hoes erboven dichtgaat', (t) async {
      await bouw(t, scherm, kop: 700);
      // Ver genoeg naar beneden: bovenaan de pagina is er niets om terug te schuiven.
      rol.jumpTo(600);
      await t.pump();
      await tik(t, titel('All For You'));
      final f = titel('Design Of A Decade');
      final y = t.getTopLeft(f).dy;
      await t.tap(f);
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getTopLeft(f).dy, closeTo(y, 1), reason: 'na ${i * 16} ms sprong de titel onder de vinger weg');
      }
    });
  }

  testWidgets('dubbel tikken op een plaat onder een open hoes opent díe plaat', (t) async {
    await bouw(t, _gsm);
    await tik(t, titel('All For You'));
    await dubbeltik(t, titel('Together Again'));
    await t.pumpAndSettle();
    expect(open, ['Together Again']);
  });

  testWidgets('de cd wacht op zijn scan, maar hooguit een kwart tel', (t) async {
    await bouw(t, _gsm);
    await t.tap(titel('The Velvet Rope'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(hoes(t).uitgeschoven, isFalse, reason: 'dan schuift er een getekende schijf uit en komt jouw cd er later over');
    await t.pump(const Duration(milliseconds: 160));
    await t.pump();
    expect(hoes(t).uitgeschoven, isTrue);
    await t.pumpAndSettle();
  });

  testWidgets('drie snelle tikken openen één keer', (t) async {
    open = [];
    await bouw(t, _gsm);
    final plek = t.getCenter(titel('The Velvet Rope'));
    for (var i = 0; i < 3; i++) {
      await t.tapAt(plek);
    }
    await t.pumpAndSettle();
    expect(open, ['The Velvet Rope']);
  });

  testWidgets('iPad: bij een lange lijst schuift de hoes mee, zodat je de cd ziet', (t) async {
    await bouw(t, _ipad, n: 16, kop: 100);
    rol.jumpTo(420);
    await t.pump();
    await t.pump();
    final r = t.getRect(find.byType(AlbumArt));
    expect(r.top, greaterThanOrEqualTo(0), reason: 'de hoes schoof met de eerste regels uit beeld');
    expect(r.bottom, lessThanOrEqualTo(_ipad.height));
  });

  testWidgets('iPad: een tweede tik terwijl de pagina naar de cd schuift, telt', (t) async {
    await bouw(t, _ipad, kop: 560);
    final plek = t.getCenter(titel('All For You'));
    await t.tapAt(plek);
    for (var i = 0; i < 23; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(rol.offset, greaterThan(0), reason: 'het paneel stak onder de spelerbalk');
    await t.tapAt(t.getCenter(titel('All For You')));
    await t.pumpAndSettle();
    expect(open, ['All For You']);
  });

  testWidgets('wie zelf schuift terwijl de hoes openklapt, houdt de pagina', (t) async {
    await bouw(t, _gsm, kop: 560);
    await t.tap(titel('All For You'));
    await t.pump(const Duration(milliseconds: 16));
    await t.pump(const Duration(milliseconds: 16));
    final g = await t.startGesture(const Offset(200, 500));
    await g.moveBy(const Offset(0, -40));
    await t.pump(const Duration(milliseconds: 16));
    await g.moveBy(const Offset(0, -200));
    await t.pump(const Duration(milliseconds: 16));
    final na = rol.offset;
    await t.pump(const Duration(milliseconds: 100));
    expect(rol.offset, closeTo(na, 1), reason: 'de pagina trok zich onder de vinger uit');
    await g.up();
    await t.pumpAndSettle();
  });

  group('zoals het was', () {
    Future<TestGesture> muis(WidgetTester t, Finder f) async {
      final m = await t.createGesture(kind: PointerDeviceKind.mouse);
      await m.addPointer(location: Offset.zero);
      addTearDown(m.removePointer);
      await m.moveTo(t.getCenter(f));
      await t.pump();
      return m;
    }

    testWidgets('muis: aanwijzen haalt de cd eruit, één klik opent', (t) async {
      await bouw(t, const Size(1400, 900));
      bureaubladVoorToets = true;
      final m = await muis(t, titel('The Velvet Rope'));
      expect(hoes(t).album, 'The Velvet Rope');
      expect(hoes(t).uitgeschoven, isTrue);
      await m.down(t.getCenter(titel('The Velvet Rope')));
      await m.up();
      await t.pumpAndSettle();
      expect(open, ['The Velvet Rope']);
    });

    testWidgets('muis in een smal venster: één klik opent meteen', (t) async {
      await bouw(t, const Size(700, 900));
      bureaubladVoorToets = true;
      await t.tap(titel('The Velvet Rope'), kind: PointerDeviceKind.mouse);
      await t.pump();
      expect(open, ['The Velvet Rope']);
      await t.pumpAndSettle();
    });

    testWidgets('toetsenbord: Enter opent', (t) async {
      await bouw(t, _ipad);
      Focus.of(t.element(titel('The Velvet Rope'))).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(open, ['The Velvet Rope']);
    });
  });
}
