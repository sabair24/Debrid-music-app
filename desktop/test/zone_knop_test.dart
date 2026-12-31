/// "Speelt op: … ▾" en het blad met de zones (Saber, 21-10-2026). Deelstap 2.1: zien wat er overal
/// speelt, en hier verder luisteren vanaf elke zone.
library;

import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show ZoneKiesKnop, zoneKnoppenMetWoord;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart' show RepeatMode;
import 'package:debridmusic/verder_luisteren.dart';
import 'package:debridmusic/zone_lijst.dart';
import 'package:debridmusic/zone_speler.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Bron implements VerderBron {
  final gespeeld = <String>[];

  @override
  String get mijnId => 'gsm-1';

  @override
  bool get ikSpeel => false;

  @override
  Track? nummer(String id) =>
      Track(path: 'http://pc.invalid/stream/$id.flac', title: 'Nummer $id', artist: 'X', album: 'A');

  @override
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal() async => null;

  @override
  Future<void> speel(List<Track> rij, int index, Duration positie,
      {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest}) async {
    gespeeld.add('${rij[index].title}@${positie.inSeconds}');
  }

  @override
  void pauzeer() {}
}

const _nu = 1000000;

Map<String, dynamic> _lijst({bool pcSpeelt = true}) => {
      'nu': _nu,
      'zones': [
        const ZoneStaat(id: 'dev:gsm-1', soort: ZoneSoort.gsm, naam: 'Galaxy', online: true).toJson(),
        ZoneStaat(
          id: 'dev:pc-THUIS',
          soort: ZoneSoort.pc,
          naam: 'THUIS',
          online: true,
          playing: pcSpeelt,
          trackId: 'b',
          titel: 'Be My Lover',
          artiest: 'La Bouche',
          positionMs: 60000,
          durationMs: 240000,
          opMs: _nu - 5000,
        ).toJson(),
        const ZoneStaat(id: 'dev:ipad-1', soort: ZoneSoort.tablet, naam: 'iPad').toJson(),
      ],
    };

Widget _app(ZoneLijst lijst, VerderLuisteren v) => MultiProvider(
      providers: [
        ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
        ChangeNotifierProvider<VerderLuisteren>.value(value: v),
        ChangeNotifierProvider<ZoneLijst>.value(value: lijst),
      ],
      child: const MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 360, child: ZoneKiesKnop())))),
    );

void main() {
  testWidgets('een pc zonder zones: geen knop', (t) async {
    final v = VerderLuisteren(_Bron(), klok: () => _nu);
    await t.pumpWidget(_app(ZoneLijst(hier: 'dev:gsm-1', klok: () => _nu), v));
    expect(find.byKey(const ValueKey('zone-kies')), findsNothing);
  });

  testWidgets('"Speelt op: dit toestel", het blad toont elke zone, en "Hierheen" neemt over', (t) async {
    // Zoals op een aanraakscherm: een woordje onder elk icoon.
    zoneKnoppenMetWoord = true;
    addTearDown(() => zoneKnoppenMetWoord = null);
    final bron = _Bron();
    final v = VerderLuisteren(bron, klok: () => _nu);
    final lijst = ZoneLijst(hier: 'dev:gsm-1', klok: () => _nu)..zet(_lijst());
    final gevraagd = <String>[];
    lijst.haalStand = (zone) async {
      gevraagd.add(zone);
      return {
        'trackId': 'b',
        'positionMs': 60000,
        'queue': ['a', 'b'],
        'index': 1,
        'playing': true,
        'updatedAt': _nu - 5000,
        'deviceId': 'pc-THUIS',
        'deviceName': 'THUIS',
      };
    };
    await t.pumpWidget(_app(lijst, v));
    expect(find.text('Speelt op: Galaxy'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Galaxy · dit toestel'), findsOneWidget);
    expect(find.text('Speelt niets'), findsOneWidget);
    expect(find.text('Nummer b — X'), findsOneWidget, reason: 'het nummer zoals dit toestel het kent');
    expect(find.textContaining('Speelt · 1:05 / 4:00'), findsOneWidget, reason: 'de plek schuift op sinds de melding');
    expect(find.text('Niet bereikbaar'), findsOneWidget, reason: 'de iPad is er niet');
    expect(find.text('Hierheen'), findsOneWidget, reason: 'alleen bij een ander toestel dat iets speelt');

    await t.tap(find.text('Hierheen'));
    await t.pump(const Duration(milliseconds: 400));
    expect(gevraagd, ['dev:pc-THUIS']);
    expect(bron.gespeeld, ['Nummer b@65']);
    await t.pump(const Duration(seconds: 1));
  });

  // Met de knop van het boekje erbij bleef op een smalle gsm "Speelt o…" over (31-12-2026): dan liever de naam.
  testWidgets('op een smal toestel staat er alleen waar het speelt', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(ZoneLijst(hier: 'dev:gsm-1', klok: () => _nu)..zet(_lijst()), VerderLuisteren(_Bron(), klok: () => _nu)));
    expect(find.text('Galaxy'), findsOneWidget);
    expect(find.textContaining('Speelt op'), findsNothing);
  });

  testWidgets('"Hierheen" op de kaart van een groep waar dit toestel in meespeelt: via de pc, niet zelf overnemen',
      (t) async {
    // 12-12-2026, de proef op 3.9.798: zelf overnemen telt niet zolang dit toestel volgt (VerderLuisteren.meldNu, inGroep),
    // dus de leider speelde door en dit toestel speelde mee: er gebeurde niets. De pc haalt het eerst uit de groep
    // (LanServer._uitGroep) en laat het dan overnemen.
    final bron = _Bron();
    final v = VerderLuisteren(bron, klok: () => _nu);
    final l = _lijst();
    final zones = [for (final z in l['zones'] as List) Map<String, dynamic>.from(z as Map)];
    zones[1]['groep'] = ['dev:pc-THUIS', 'dev:gsm-1'];
    final lijst = ZoneLijst(hier: 'dev:gsm-1', klok: () => _nu)..zet({'nu': _nu, 'zones': zones});
    final gehaald = <String>[];
    lijst.haalStand = (zone) async {
      gehaald.add(zone);
      return null;
    };
    final verplaatst = <String>[];
    lijst.verplaats = (van, naar) async {
      verplaatst.add('$van → $naar');
      return null;
    };
    await t.pumpWidget(_app(lijst, v));
    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('zone-verder-dev:pc-THUIS')));
    await t.pump(const Duration(milliseconds: 400));
    expect(verplaatst, ['dev:pc-THUIS → dev:gsm-1'], reason: 'de pc haalt dit toestel uit de groep en laat het overnemen');
    expect(gehaald, isEmpty, reason: 'niet zelf de stand halen en overnemen');
    expect(bron.gespeeld, isEmpty);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('verplaatst: vijf seconden "Verplaatst naar …", dan wat er klaarstaat; lang gepauzeerd telt als niets',
      (t) async {
    // Saber, 23-10-2026: "als ik ze verplaats blijft op de andere ook, om den duur weet ik niet meer welke speelt".
    final v = VerderLuisteren(_Bron(), klok: () => _nu);
    final lijstOp = {
          'nu': _nu,
          'zones': [
            const ZoneStaat(id: 'dev:gsm-1', soort: ZoneSoort.gsm, naam: 'Galaxy', online: true).toJson(),
            ZoneStaat.fromJson({
              ...const ZoneStaat(
                id: 'dev:pc-THUIS',
                soort: ZoneSoort.pc,
                naam: 'THUIS',
                online: true,
                trackId: 'b',
                positionMs: 60000,
                durationMs: 240000,
                opMs: _nu - 1000,
              ).toJson(),
              'verplaatstNaar': 'Galaxy',
              'verplaatstOp': _nu - 1000,
            }).toJson(),
            const ZoneStaat(
              id: 'dev:ipad-1',
              soort: ZoneSoort.tablet,
              naam: 'iPad',
              online: true,
              trackId: 'c',
              positionMs: 30000,
              opMs: _nu - 11 * 60000,
            ).toJson(),
          ],
        };
    var klok = _nu;
    final lijst = ZoneLijst(hier: 'dev:gsm-1', klok: () => klok)..zet(lijstOp);
    await t.pumpWidget(_app(lijst, v));
    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Verplaatst naar Galaxy'), findsOneWidget);
    expect(find.byKey(const ValueKey('zone-verder-dev:pc-THUIS')), findsNothing,
        reason: 'de muziek van de pc speelt nu hier; daar is niets meer om over te nemen');
    expect(find.byKey(const ValueKey('zone-verder-dev:ipad-1')), findsOneWidget,
        reason: 'lang gepauzeerd telt als niets, maar verder spelen kan nog');
    expect(find.text('Speelt niets'), findsNWidgets(2), reason: 'dit toestel, en de iPad na elf minuten pauze');
    expect(find.text('Laatst: Nummer c — X · 11 min geleden'), findsOneWidget);

    // Het blad tikt elke seconde: na vijf seconden staat er wat er nu is.
    klok += 5000;
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Verplaatst naar Galaxy'), findsNothing);
    // Op de pc staat het nummer nog op pauze, en het klinkt nergens anders (Saber, 25-12-2026: "Hij zegt niets op tv
    // maar er is wel degelijk iets op tv").
    expect(find.text('Staat klaar: Nummer b — X'), findsOneWidget);
    expect(find.text('Speelt niets'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('zone-verder-dev:pc-THUIS')), findsNothing);

    // Speelt Galaxy datzelfde nummer, dan staat het daar al: niet twee keer.
    final zones = [for (final z in lijstOp['zones'] as List) Map<String, dynamic>.from(z as Map)];
    zones[0].addAll({'playing': true, 'trackId': 'b', 'titel': 'Nummer b', 'artiest': 'X', 'opMs': klok});
    lijst.zet({'nu': klok, 'zones': zones});
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Staat klaar'), findsNothing);
    expect(find.text('Nummer b — X'), findsOneWidget);
    expect(find.text('Speelt niets'), findsNWidgets(2), reason: 'de pc, en de iPad na elf minuten pauze');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('een rij aantikken kiest die zone: de knop zegt waar je naar kijkt (stap 2.2)', (t) async {
    final v = VerderLuisteren(_Bron(), klok: () => _nu);
    final lijst = ZoneLijst(hier: 'dev:gsm-1', klok: () => _nu)..zet(_lijst());
    final bewaard = <String>[];
    final gekozen = GekozenZone(
      lijst: lijst,
      bewaar: bewaard.add,
      maak: (id) => ZoneSpeler(
        lijst: lijst,
        zoneId: id,
        nummer: v.bron.nummer,
        idVan: (t) => t.title,
        hoesVan: (_) => null,
        stuur: (_) async => null,
      ),
    );
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LibraryStore>(create: (_) => LibraryStore()),
        ChangeNotifierProvider<VerderLuisteren>.value(value: v),
        ChangeNotifierProvider<ZoneLijst>.value(value: lijst),
        ChangeNotifierProvider<GekozenZone>.value(value: gekozen),
      ],
      child: const MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 360, child: ZoneKiesKnop())))),
    ));
    expect(find.text('Speelt op: Galaxy'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget, reason: 'het vinkje bij dit toestel');

    await t.tap(find.byKey(const ValueKey('zone-kies-dev:pc-THUIS')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(gekozen.opAfstand?.zoneId, 'dev:pc-THUIS');
    expect(bewaard, ['dev:pc-THUIS'], reason: 'per toestel onthouden');
    expect(find.text('Speelt op: THUIS'), findsOneWidget);

    // "Hier verder" vanaf de pc: de muziek speelt nu hier, dus bedien je dit toestel weer (niet de pc die stopt).
    lijst.haalStand = (zone) async => {
          'trackId': 'b',
          'positionMs': 60000,
          'queue': ['b'],
          'index': 0,
          'playing': true,
          'updatedAt': _nu - 5000,
          'deviceId': 'pc-THUIS',
          'deviceName': 'THUIS',
        };
    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('zone-verder-dev:pc-THUIS')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(gekozen.opAfstand, isNull);
    expect(find.text('Speelt op: Galaxy'), findsOneWidget);

    // Bedien je een andere zone, dan blijft dat zo (zoals bij "Verplaats naar"; Saber: "bedienen blijft lijk nu").
    gekozen.kies('dev:ipad-1');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('zone-kies')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('zone-verder-dev:pc-THUIS')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(gekozen.opAfstand?.zoneId, 'dev:ipad-1');
    gekozen.dispose();
    await t.pump(const Duration(seconds: 1));
  });
}
