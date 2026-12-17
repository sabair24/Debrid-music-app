/// Een tik op een liedje dat je nog niet hebt, telt als jouw vraag, en niet als radio (17-12-2026).
///
/// Saber: "bij de searchbar functie als ik een liedje zoek kan ik klikken en die zou beginnen spelen zogezegd, maar
/// merk dat dit vaak niet werkt of heel lang moet wachten, terwijl als ik apart ga downloaden dan begint die bijna
/// instant". Gemeten in het logboek van de pc: een tik op "Wes — Alane" wachtte 230 s in de zoekrem als
/// "(achtergrond)", dezelfde download via ⬇ stond er na 17 s. Een tik met "hierna" of "nu, de rest blijft" ging als
/// radiohaal naar de pc, en het eindigen van die ene tik brak de halen van elke lopende radio af.
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/groeistroom.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pc_radiobron.dart';
import 'package:debridmusic/lan/radiohaler.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/soulseek.dart' show SoulseekFile;
import 'package:flutter_test/flutter_test.dart';

Future<void> _totDat(bool Function() klaar) async {
  for (var i = 0; i < 300 && !klaar(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(klaar(), isTrue);
}

/// Onthoudt hoe er gehaald werd, en landt pas als de toets het zegt.
class _Dm extends DownloadManager {
  _Dm(super.online, super.soulseek, super.musicRoot, super.onLibraryChanged);
  final landen = <String, Completer<String?>>{};
  final los = <String, bool>{};
  final metGroei = <String, bool>{};
  var gestaakt = 0;

  @override
  Future<String?> haalEnLaatHoren(
      {required String artiest,
      required String titel,
      int? seconden,
      int? jaar,
      Groei? vroeg,
      bool zoekDaarnaBeter = false,
      bool losVanDeRadio = false,
      String? album,
      void Function(void Function() stop)? bijStop,
      SoulseekFile? alleen}) {
    los[titel] = losVanDeRadio;
    metGroei[titel] = vroeg != null;
    return (landen[titel] = Completer<String?>()).future;
  }

  @override
  Future<String?> haalVoorRadio({required String artiest, required String titel, int? seconden, int? jaar}) =>
      haalEnLaatHoren(artiest: artiest, titel: titel, seconden: seconden, jaar: jaar);

  @override
  int staakRadiohalen() {
    gestaakt++;
    return 0;
  }
}

/// Soulseek met een login, die de leen telt.
class _Slsk extends SoulseekService {
  _Slsk(super.settings);
  var open = 0;

  @override
  bool get available => true;

  @override
  String? get whyNotLogin => null;

  @override
  void Function() leaseVoorRadio() {
    open++;
    return () => open--;
  }
}

class _Pc extends RemoteClient {
  _Pc(this.antwoord) : super(RemoteEndpoint(baseUrl: Uri.parse('http://192.168.0.2:47820'), token: 't'));
  final Map<String, dynamic> Function(Map<String, dynamic> vraag) antwoord;
  final vragen = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> ask(String path, Map<String, dynamic> body) async {
    vragen.add(body);
    return antwoord(body);
  }
}

void main() {
  late Directory map;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_tik_');
    setAppDirForTest(map.path);
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  (_Dm, _Slsk, Radiohaler) pc({bool vroeg = true}) {
    final c = AppSettings()..vroegLuisteren = vroeg;
    final s = _Slsk(c);
    final d = _Dm(OnlineService(c), s, map.path, () async {});
    return (d, s, Radiohaler(d, s, LibraryStore()..configDirOverride = map.path, c));
  }

  group('op de pc', () {
    test('DE KERN: een tik zonder meeluisteren (hierna, achteraan) is geen radiohaal', () async {
      final (d, _, h) = pc();
      h.haal(artiest: 'Wes', titel: 'Alane', zoekBeter: true);
      h.haal(artiest: 'Wes', titel: 'Midiwa Bôl');
      await _totDat(() => d.landen.length == 2);
      expect(d.los['Alane'], isTrue, reason: 'anders wacht hij als "(achtergrond)" achter de radio en de jacht');
      expect(d.los['Midiwa Bôl'], isFalse, reason: 'een radiohaal blijft een radiohaal');
    });

    test('DE KERN: ook met "al spelen terwijl het binnenkomt" uit neemt een tik de snelle weg, maar klinkt hij niet vroeg',
        () async {
      final (d, _, h) = pc(vroeg: false);
      final tik = h.haal(artiest: 'Wes', titel: 'Alane', zoekBeter: true);
      await _totDat(() => d.landen.isNotEmpty);
      expect(d.los['Alane'], isTrue);
      expect(d.metGroei['Alane'], isTrue, reason: 'zonder groei gaat hij de uploaders een voor een af');
      expect(h.stand(tik.id).containsKey('groei'), isFalse, reason: 'de instelling van de pc beslist of het vroeg klinkt');
    });

    test('DE KERN: een radio die stopt, laat de tik lopen', () async {
      final (d, _, h) = pc();
      final radio = h.haal(artiest: 'A', titel: 'Van de radio');
      final tik = h.haal(artiest: 'Wes', titel: 'Alane', zoekBeter: true);
      await _totDat(() => d.landen.length == 2);
      h.einde();
      expect(h.stand(radio.id)['stand'], 'mislukt');
      expect(h.stand(tik.id)['stand'], 'onderweg');
    });

    test('een tik leent de aanmelding niet, en zolang hij loopt wacht de blijvende jacht', () async {
      final (d, s, h) = pc();
      expect(h.begin(tik: true), isNull);
      expect(s.open, 0, reason: 'niemand geeft die leen terug: een tik eindigt niet zoals een radio');
      expect(h.inGebruik, isFalse);
      final tik = h.haal(artiest: 'Wes', titel: 'Alane', zoekBeter: true);
      await _totDat(() => d.landen.isNotEmpty);
      expect(s.open, 0);
      expect(h.inGebruik, isTrue);
      d.landen['Alane']!.complete(null);
      await _totDat(() => h.stand(tik.id)['stand'] != 'onderweg');
      expect(h.inGebruik, isFalse);
      // Een radio leent hem wel.
      expect(h.begin(), isNull);
      expect(s.open, 1);
      h.einde();
      expect(s.open, 0);
    });

    test('hoeveel er binnen is, gaat mee met de stand', () async {
      final (d, _, h) = pc();
      final tik = h.haal(artiest: 'Wes', titel: 'Alane', zoekBeter: true);
      await _totDat(() => d.landen.isNotEmpty && tik.groei != null);
      expect(h.stand(tik.id).containsKey('deel'), isFalse, reason: 'er stuurt nog niemand');
      final half = File('${map.path}${Platform.pathSeparator}half.flac')..writeAsBytesSync(List.filled(250, 1));
      tik.groei!.poging(pad: half.path, totaal: 1000);
      expect(h.stand(tik.id)['deel'], closeTo(.25, .001));
    });
  });

  group('op een toestel', () {
    test('DE KERN: een tik eindigt de radio van een ander niet', () async {
      final c = _Pc((v) => switch (v['op']) {
            'begin' => {'ok': true},
            'haal' => {'id': 'r1'},
            _ => {'stand': 'mislukt'},
          });
      final bron = PcRadiobron(library: LibraryStore(), clientOf: () => c, peilritme: Duration.zero, tik: true);
      expect(await bron.begin(), isNull);
      expect(await bron.haal(Radioplek(artiest: 'Wes', titel: 'Alane'), zoekBeter: true), isNull);
      bron.einde();
      await Future<void>.delayed(Duration.zero);
      expect(c.vragen.first, {'op': 'begin', 'tik': true});
      expect([for (final v in c.vragen) v['op']], isNot(contains('einde')),
          reason: '"einde" breekt op de pc elke lopende radiohaal af');
    });

    test('de voortgang van de pc komt door', () async {
      var peilingen = 0;
      final c = _Pc((v) {
        if (v['op'] == 'haal') return {'id': 'r1'};
        return switch (++peilingen) {
          1 => {'stand': 'onderweg'},
          2 => {'stand': 'onderweg', 'deel': .4},
          _ => {'stand': 'mislukt'},
        };
      });
      final delen = <double>[];
      final bron = PcRadiobron(library: LibraryStore(), clientOf: () => c, peilritme: Duration.zero, tik: true);
      await bron.haal(Radioplek(artiest: 'Wes', titel: 'Alane'), zoekBeter: true, voortgang: delen.add);
      expect(delen, [.4]);
    });
  });
}
