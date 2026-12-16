// Saber, 13-12-2026: "en men kerst verezameling is leeg ? had nochtans doorgegeven apart bijhouden".
//
// De kerstradio op de Mac hield wat bleef apart in "Kerstmuziek" (het voorstel "Apart houden", 08:36). Acht van de
// negen nummers kregen onderweg een duim, Slade niet. Bij het afsluiten (08:41:47) stond Slade dus bij "Deze gaan weg"; hij
// tikte "Toch houden" en "Afsluiten" — en er verhuisde niets. Zonder iets om weg te gooien keerde het overzicht terug
// vóór het verhuizen: geen verzoek aan de pc, geen scan (gemeten in haper.log en start.log), en de notitie was weg. Om
// 08:49 zette een verzamelvoorstel ze er alsnog in, per artiest — Michael Bublé, "Holly Jolly Christmas", belandde zo
// in "Vocal jazz".
import 'dart:io';

import 'package:debridmusic/afspeellijsten.dart';
import 'package:debridmusic/favorieten.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show toonRadioOverzicht;
import 'package:debridmusic/online.dart' show DownloadManager;
import 'package:debridmusic/oordelen.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/radiosessie.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Speler implements PlayerStore {
  @override
  Future<List<RadioItem>> Function()? radioExtend;
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bron implements Radiobron {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Wat er naar een verzameling zou gaan, zonder iets te verplaatsen.
class _Bib extends LibraryStore {
  final verhuisd = <({List<String> paden, String? naam})>[];

  @override
  Future<({int verhuisd, int bezet})> naarVerzameling(Iterable<String> paden, String? naam) async {
    final lijst = paden.toList();
    verhuisd.add((paden: lijst, naam: naam));
    return (verhuisd: lijst.length, bezet: 0);
  }
}

class _Downloads extends ChangeNotifier implements DownloadManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory map;
  late File andy, slade;
  late _Bib lib;
  late RadioBesturing radio;
  late RadioSessie sessie;

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_afsluiten_');
    setAppDirForTest(map.path);
    File bestand(String naam) => File('${map.path}${Platform.pathSeparator}$naam.flac')..writeAsBytesSync([1]);
    andy = bestand('Andy Williams - Happy Holidays');
    slade = bestand('Slade - Merry Xmas Everybody');
    lib = _Bib();
    radio = RadioBesturing(speler: _Speler(), bron: _Bron());
    sessie = RadioSessie(naam: 'kerstmuziek', begonnenMs: 0, verzameling: 'Kerstmuziek', gehaald: [
      Gehaald(pad: andy.path, artiest: 'Andy Williams', titel: 'Happy Holidays', id: 'andy', bytes: 1),
      Gehaald(pad: slade.path, artiest: 'Slade', titel: 'Merry Xmas Everybody', id: 'slade', bytes: 1),
    ]);
    radio.openstaand = sessie;
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> open(WidgetTester tester, Map<String, dynamic> duimen) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<RadioBesturing>.value(value: radio),
        ChangeNotifierProvider<LibraryStore>.value(value: lib),
        ChangeNotifierProvider<Oordelen>.value(value: Oordelen()..vanServer(duimen)),
        ChangeNotifierProvider<Favorieten>.value(value: Favorieten()),
        ChangeNotifierProvider<Afspeellijsten>.value(value: Afspeellijsten()),
        ChangeNotifierProvider<DownloadManager>.value(value: _Downloads()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => toonRadioOverzicht(context, sessie),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // De melding van zes seconden mag uitlopen, anders staat er bij het einde nog een klok.
  Future<void> uitlopen(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
  }

  testWidgets('DE KERN: "Toch houden" op wat weg zou gaan, dan "Afsluiten" — wat blijft gaat toch naar de verzameling',
      (tester) async {
    await open(tester, {'andy': 'up'});
    expect(find.text('DEZE GAAN WEG'), findsOneWidget);
    await tester.tap(find.text('Toch houden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Afsluiten'));
    await tester.pumpAndSettle();
    expect(lib.verhuisd, hasLength(1), reason: 'niets weg te gooien is geen reden om niet te verhuizen');
    expect(lib.verhuisd.single.naam, 'Kerstmuziek');
    expect(lib.verhuisd.single.paden, unorderedEquals([andy.path, slade.path]));
    expect(find.textContaining('naar “Kerstmuziek”'), findsOneWidget, reason: 'en het zegt het');
    await uitlopen(tester);
  });

  testWidgets('alles al gehouden: geen blad, en meteen naar de verzameling', (tester) async {
    await open(tester, {'andy': 'up', 'slade': 'up'});
    expect(find.text('DEZE GAAN WEG'), findsNothing);
    expect(lib.verhuisd.single.naam, 'Kerstmuziek');
    expect(lib.verhuisd.single.paden, unorderedEquals([andy.path, slade.path]));
    await uitlopen(tester);
  });

  testWidgets('een kerstnummer uit een radio voor Vocal jazz gaat naar Kerstmuziek, en het scherm zegt dat vooraf',
      (tester) async {
    // Saber, 16-12-2026: "Ja als het kerst is altijd naar kerst ongeacht, wat dit wil ik niet horen in de zomer haha".
    final buble = File('${map.path}${Platform.pathSeparator}Michael Bublé - Feeling Good.flac')..writeAsBytesSync([1]);
    sessie = RadioSessie(naam: 'Michael Bublé', begonnenMs: 0, verzameling: 'Vocal jazz', gehaald: [
      Gehaald(pad: buble.path, artiest: 'Michael Bublé', titel: 'Feeling Good', id: 'buble', bytes: 1),
      Gehaald(pad: andy.path, artiest: 'Andy Williams', titel: 'Happy Holidays', id: 'andy', bytes: 1),
      Gehaald(pad: slade.path, artiest: 'Slade', titel: 'Coz I Luv You', id: 'slade', bytes: 1),
    ]);
    radio.openstaand = sessie;
    expect(radio.inNotitie(andy.path), isTrue, reason: 'de kerstwachter blijft eraf tot je beslist hebt');
    await open(tester, {'andy': 'up', 'buble': 'up'});
    expect(find.textContaining('Kerstmuziek'), findsOneWidget);
    await tester.tap(find.text('Toch houden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Afsluiten'));
    await tester.pumpAndSettle();
    expect({for (final v in lib.verhuisd) v.naam: v.paden}, {
      'Vocal jazz': unorderedEquals([buble.path, slade.path]),
      'Kerstmuziek': [andy.path],
    });
    expect(radio.inNotitie(andy.path), isFalse);
    await uitlopen(tester);
  });

  testWidgets('"Later beslissen" verhuist niets en laat het overzicht staan', (tester) async {
    await open(tester, {'andy': 'up'});
    await tester.tap(find.text('Later beslissen'));
    await tester.pumpAndSettle();
    expect(lib.verhuisd, isEmpty);
    expect(radio.openstaand, same(sessie));
  });
}
