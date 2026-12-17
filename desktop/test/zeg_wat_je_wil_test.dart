/// Het venster "Zeg wat je wil horen" zelf: wat gebeurt er met een zin die je typt?
///
/// Saber, 17-12-2026: *"ik vroeg daarnet om men gehele bib te shuffelen en gaf mee een radio ?? dat moest hij eigenlijk
/// verstaan als doe dit"*. Elke getypte zin die niet met een bekend woord begon, werd zonder iets te vragen een radio.
library;

import 'dart:io';

import 'package:debridmusic/afspeellijsten.dart';
import 'package:debridmusic/favorieten.dart';
import 'package:debridmusic/inspraak.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show toonRadioUitZin;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/oordelen.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/verder_luisteren.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Track _t(String artiest, String titel, {String? verz}) =>
    Track(path: 'pc/$titel.flac', title: titel, artist: artiest, album: 'P', verzameling: verz);

/// De pc: [antwoord] is wat het goedkope model van de zin maakt.
class _Pc extends RemoteClient {
  _Pc() : super(RemoteEndpoint(baseUrl: Uri.parse('http://192.168.0.2:47820'), token: 't'));
  Map<String, dynamic> antwoord = {};
  final vragen = <Map<String, dynamic>>[];
  List<String> get ops => [for (final v in vragen) '${v['op']}'];

  @override
  Future<Map<String, dynamic>> ask(String path, Map<String, dynamic> body) async {
    vragen.add(body);
    return switch (body['op']) {
      'opdracht' => {
          'opdracht': {'doe': '', 'getal': -1, 'waar': [], 'van': '', 'lijst': '', 'schud': false, 'items': [], ...antwoord}
        },
      'plan' => {
          'genre': 'jazz',
          'aantal': 60,
          'aantalGenoemd': false,
          'zaadArtiesten': ['Miles Davis', 'Chet Baker'],
          'stemming': 'rustig',
        },
      _ => <String, dynamic>{},
    };
  }
}

class _Lib extends LibraryStore {
  _Lib(this.pc) {
    tracks.addAll([_t('Queen', 'Innuendo'), _t('Wes', 'Alane'), _t('Mariah Carey', 'Kerst', verz: 'Kerstmuziek')]);
  }
  final _Pc pc;
  @override
  RemoteClient? get remote => pc;
  @override
  bool get isRemote => true;
}

class _Speler extends ChangeNotifier implements PlayerStore {
  final gedaan = <String>[];
  @override
  bool get playing => false;
  @override
  bool get speeltErgens => false;
  @override
  Track? get current => null;
  @override
  String? get speelFout => null;
  @override
  Future<void> shuffleAll(List<Track> l) async => gedaan.add('schud ${([for (final t in l) t.title]..sort()).join(',')}');
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Bron implements VerderBron {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Verder extends ChangeNotifier implements VerderLuisteren {
  @override
  final VerderBron bron = _Bron();
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Radio extends ChangeNotifier implements RadioBesturing {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  late Directory map;
  late _Pc pc;
  late _Speler speler;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_zeg_');
    setAppDirForTest(map.path);
    inspraakKan.value = false;
    pc = _Pc();
    speler = _Speler();
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> open(WidgetTester t) async {
    late BuildContext ctx;
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettings>.value(value: AppSettings()),
        ChangeNotifierProvider<LibraryStore>.value(value: _Lib(pc)),
        ChangeNotifierProvider<PlayerStore>.value(value: speler),
        ChangeNotifierProvider<Favorieten>.value(value: Favorieten()),
        ChangeNotifierProvider<Afspeellijsten>.value(value: Afspeellijsten()),
        ChangeNotifierProvider<VerderLuisteren>.value(value: _Verder()),
        ChangeNotifierProvider<RadioBesturing>.value(value: _Radio()),
        ChangeNotifierProvider<Oordelen>.value(value: Oordelen()),
      ],
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      }))),
    ));
    toonRadioUitZin(ctx);
    await t.pumpAndSettle();
  }

  Future<void> zeg(WidgetTester t, String zin, {String knop = 'Doe het'}) async {
    await t.enterText(find.byType(TextField), zin);
    await t.pump();
    await t.tap(find.text(knop));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Set<String> gekozen(WidgetTester t) => {
        for (final c in t.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
          if (c.selected) (c.label as Text).data!
      };

  testWidgets('DE KERN: "ik wil men gehele bib shuffelen" speelt meteen, zonder model en zonder radio', (t) async {
    await open(t);
    await zeg(t, 'ik wil men gehele bib shuffelen');
    expect(speler.gedaan, ['schud Alane,Innuendo'], reason: 'zonder de kerstverzameling');
    expect(pc.vragen, isEmpty, reason: 'gratis');
    expect(find.textContaining('je hele bibliotheek, door elkaar'), findsOneWidget);
    expect(gekozen(t), {'Opdracht'});
  });

  testWidgets('een leeg venster kiest nog niets; niet te zien aan de woorden: het goedkope model beslist', (t) async {
    await open(t);
    expect(find.text('DOEN, RADIO OF LIJST'), findsOneWidget);
    expect(gekozen(t), isEmpty);
    pc.antwoord = {
      'actie': 'spelen',
      'schud': true,
      'items': [
        {'wat': 'alles', 'artiest': 'Queen', 'genoemd': true, 'titel': '', 'versie': '', 'zeker': true},
        {'wat': 'alles', 'artiest': 'Wes', 'genoemd': true, 'titel': '', 'versie': '', 'zeker': true},
      ],
    };
    await zeg(t, 'queen en wes wil ik horen');
    expect(pc.ops, ['opdracht'], reason: 'niet naar het grote model');
    expect(pc.vragen.single['kent'], ['bibliotheek']);
    expect(speler.gedaan, ['schud Alane,Innuendo']);
    expect(gekozen(t), {'Opdracht'});
  });

  testWidgets('zegt het model radio, dan gaat het vanzelf verder als radio — en die start je zelf', (t) async {
    await open(t);
    pc.antwoord = {'actie': 'radio'};
    await zeg(t, 'rustige jazz');
    expect(pc.ops, ['opdracht', 'plan']);
    expect(gekozen(t), {'Radio'});
    expect(find.text('Radio starten'), findsOneWidget);
    // Een volgende zin begint opnieuw: het plan van de vorige blijft niet klaarstaan.
    await t.enterText(find.byType(TextField), 'shuffle alles');
    await t.pump();
    expect(find.text('Radio starten'), findsNothing);
    expect(gekozen(t), {'Opdracht'});
  });

  testWidgets('een deel van je bibliotheek dat de app niet kan opzoeken, wordt ook een radio', (t) async {
    await open(t);
    pc.antwoord = {
      'actie': 'spelen',
      'items': [
        {'wat': 'bibliotheek', 'artiest': '', 'genoemd': false, 'titel': 'nog nooit gehoord', 'versie': '', 'zeker': true}
      ],
    };
    await zeg(t, 'iets uit mijn bib wat ik nog nooit hoorde');
    expect(pc.ops, ['opdracht', 'plan']);
    expect(speler.gedaan, isEmpty);
  });

  testWidgets('klinkt het als een radio, dan blijft het er een, zonder eerst te vragen', (t) async {
    await open(t);
    await zeg(t, 'een radio met eurodance uit de jaren 90', knop: 'Begrijp mijn zin');
    expect(pc.ops, ['plan']);
  });

  testWidgets('geen idee: dat zegt hij, en je kan er nog een radio van maken', (t) async {
    await open(t);
    pc.antwoord = {'actie': 'onbekend'};
    await zeg(t, 'blub');
    expect(find.textContaining('Hier haal ik geen opdracht uit'), findsOneWidget);
    await t.tap(find.text('Maak er een radio van'));
    await t.pumpAndSettle();
    expect(pc.ops, ['opdracht', 'plan']);
  });

  testWidgets('wat je zelf kiest, telt; nog een tik en de app kiest weer', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField), 'rustige jazz');
    await t.tap(find.text('Radio'));
    await t.pump();
    expect(gekozen(t), {'Radio'});
    await t.tap(find.text('Radio'));
    await t.pump();
    expect(gekozen(t), isEmpty);
    await t.tap(find.text('Opdracht'));
    await t.pump();
    pc.antwoord = {'actie': 'radio'};
    await t.tap(find.text('Doe het'));
    await t.pumpAndSettle();
    expect(pc.ops, ['opdracht'], reason: 'je koos zelf: dan vraagt hij het');
    expect(find.text('Dit klinkt als een radio.'), findsOneWidget);
  });

  testWidgets('wat je zei en wat de app ervan maakte, staat in zinnen.log', (t) async {
    await open(t);
    pc.antwoord = {'actie': 'radio'};
    await zeg(t, 'rustige jazz');
    final log = File('${map.path}${Platform.pathSeparator}zinnen.log').readAsStringSync();
    expect(log, contains('getypt “rustige jazz”: open'));
    expect(log, contains('model: radio'));
  });
}
