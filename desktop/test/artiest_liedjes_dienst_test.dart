/// Het ophalen en bewaren van alle liedjes van een artiest (Saber, 30-12-2026).
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/artiest_liedjes_dienst.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _uitgave(int i) => {
  'id': 'u$i',
  'title': 'Plaat $i',
  'date': '20${(i % 90 + 10)}',
  'release-group': {'id': 'g$i', 'title': 'Plaat $i', 'primary-type': 'Album', 'first-release-date': '2000'},
  'media': [
    {
      'position': 1,
      'format': 'CD',
      'tracks': [
        {
          'position': 1,
          'title': 'Nummer $i',
          'length': 200000,
          'recording': {'title': 'Nummer $i'},
        },
      ],
    },
  ],
};

/// MusicBrainz met [totaal] uitgaven, [per] tegelijk. [zwijgt]: bij deze vragen (0, 1, …) geen antwoord.
class _Mb {
  _Mb(this.totaal, {this.zwijgt = const {}});
  static const per = 40;
  final int totaal;
  final Set<int> zwijgt;
  final vragen = <int>[];
  final voorrang = <bool>[];
  Completer<void>? wachtOp;

  Future<({List<dynamic> uitgaven, int totaal})?> blad(String mbid, int vanaf) async {
    final n = vragen.length;
    vragen.add(vanaf);
    voorrang.add(heeftVoorrang);
    await wachtOp?.future;
    if (zwijgt.contains(n)) return null;
    return (uitgaven: [for (var i = vanaf; i < totaal && i < vanaf + per; i++) _uitgave(i)], totaal: totaal);
  }
}

/// Wachten in een toets: kort, maar echt, zodat de schijf ertussen kan.
Future<void> _even(Duration _) => Future<void>.delayed(const Duration(milliseconds: 1));

void main() {
  late Directory map;
  var nu = DateTime(2026, 12, 30, 9);
  setUp(() {
    map = Directory.systemTemp.createTempSync('liedjes');
    nu = DateTime(2026, 12, 30, 9);
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {
      /* Windows houdt hem soms nog even vast */
    }
  });

  ArtiestLiedjesDienst dienst(_Mb mb, {Future<Map<String, dynamic>?> Function(String, int)? pc, String? id = 'mbid'}) =>
      ArtiestLiedjesDienst(
        blad: mb.blad,
        wie: (_) async => id,
        map: () => map.path,
        vanDePc: pc,
        nu: () => nu,
        wacht: _even,
      );

  Future<LiedjesStand> klaar(ArtiestLiedjesDienst d, [String naam = 'Angus & Julia Stone']) async {
    final v = d.volg(naam);
    while (v.value.bezig) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return v.value;
  }

  test('alle bladen na elkaar, tot alles er is', () async {
    final mb = _Mb(101);
    final s = await klaar(dienst(mb));
    expect(mb.vragen, [0, 40, 80]);
    expect(s.lijst!.platen, hasLength(101));
    expect((s.lijst!.volledig, s.mislukt), (true, false));
  });

  test('wat er al is, is meteen te doorzoeken', () async {
    final mb = _Mb(101);
    final d = dienst(mb);
    final v = d.volg('X');
    final gezien = <(int, int, bool)>[];
    v.addListener(() => gezien.add((v.value.klaar, v.value.totaal, v.value.lijst?.platen.isNotEmpty ?? false)));
    await klaar(d, 'X');
    expect(gezien, contains((40, 101, true)));
    expect(gezien, contains((80, 101, true)));
  });

  test('een tweede keer komt het van de schijf, ook na een herstart', () async {
    final mb = _Mb(50);
    await klaar(dienst(mb));
    final mb2 = _Mb(50);
    final s = await klaar(dienst(mb2));
    expect(mb2.vragen, isEmpty);
    expect(s.lijst!.platen, hasLength(50));
  });

  test('na een week opnieuw, en intussen blijft het oude staan', () async {
    await klaar(dienst(_Mb(50)));
    nu = nu.add(const Duration(days: 8));
    final mb = _Mb(51)..wachtOp = Completer<void>();
    final d = dienst(mb);
    final v = d.volg('Angus & Julia Stone');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(v.value.lijst?.platen, hasLength(50));
    mb.wachtOp!.complete();
    expect((await klaar(d)).lijst!.platen, hasLength(51));
  });

  test('"busy" is geen einde: hij vraagt het blad nog eens', () async {
    final mb = _Mb(80, zwijgt: {1, 2});
    final s = await klaar(dienst(mb));
    expect(mb.vragen, [0, 40, 40, 40]);
    expect(s.lijst!.volledig, isTrue);
  });

  test('blijft het stil, dan zegt hij dat, houdt wat er is, en begint later waar hij was', () async {
    final mb = _Mb(80, zwijgt: {for (var i = 1; i <= kLiedjesPogingen; i++) i});
    final d = dienst(mb);
    final s = await klaar(d);
    expect((s.mislukt, s.lijst!.volledig, s.lijst!.platen.length), (true, false, 40));
    expect(map.listSync(recursive: true).whereType<File>(), isEmpty, reason: 'een halve lijst blijft geen week staan');
    final t = await klaar(d);
    expect(t.lijst!.platen, hasLength(80));
    expect(mb.vragen.last, 40, reason: 'niet weer van voren af aan');
  });

  test('zonder voorrang, tot iemand zoekt', () async {
    final mb = _Mb(120)..wachtOp = Completer<void>();
    final d = dienst(mb);
    d.volg('X');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    d.volg('X', voorrang: true);
    mb.wachtOp!.complete();
    await klaar(d, 'X');
    expect(mb.vragen, [0, 40, 80], reason: 'één keer ophalen, niet twee');
    expect(mb.voorrang, [false, true, true]);
  });

  test('wie het is weet niemand: geen vraag, geen fout', () async {
    final mb = _Mb(10);
    final s = await klaar(dienst(mb, id: null));
    expect(mb.vragen, isEmpty);
    expect((s.lijst, s.onbekend), (null, true));
  });

  test('over de echte lijn: de pc geeft het, ook onderweg, en een pc zonder dienst zegt dat', () async {
    expect(weigerVanBuiten('/api/artiestliedjes', 'GET'), isNull);
    final server = LanServer(
      library: LibraryStore()..configDirOverride = map.path,
      token: 'toets',
      state: LanStateStore(File('${map.path}${Platform.pathSeparator}state.json')),
      pairing: PairingStore(),
      port: 0,
      version: '1',
    );
    expect(await server.start(), isNull);
    addTearDown(server.dispose);
    addTearDown(() => ArtiestLiedjesDienst.vast = null);
    final pc = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'toets'));
    expect(await pc.artiestLiedjes('X', 0), isNull);
    final mb = _Mb(60);
    ArtiestLiedjesDienst.vast = ArtiestLiedjesDienst(
      blad: mb.blad,
      wie: (_) async => 'mbid',
      map: () => '${map.path}/pc',
      nu: () => nu,
      wacht: _even,
    );
    expect(await pc.artiestLiedjes('X', -1), {'begonnen': true});
    final s = await klaar(dienst(_Mb(0), pc: pc.artiestLiedjes), 'X');
    expect(s.lijst!.platen, hasLength(60));
    expect(mb.vragen, [0, 40]);
  });

  group('op een toestel', () {
    test('de pc geeft het, en het blijft hier bewaard', () async {
      final pcMb = _Mb(60);
      final opPc = ArtiestLiedjesDienst(
        blad: pcMb.blad,
        wie: (_) async => 'mbid',
        map: () => '${map.path}/pc',
        nu: () => nu,
        wacht: _even,
      );
      final eigen = _Mb(60);
      final s = await klaar(dienst(eigen, pc: opPc.voorToestel));
      expect(eigen.vragen, isEmpty, reason: 'niet over de lijn van de gsm');
      expect(s.lijst!.platen, hasLength(60));
      expect((await klaar(dienst(_Mb(60), pc: (_, _) async => null))).lijst!.platen, hasLength(60));
    });

    test('geen pc: dan haalt het toestel het zelf', () async {
      final eigen = _Mb(10);
      expect((await klaar(dienst(eigen, pc: (_, _) async => null))).lijst!.platen, hasLength(10));
      expect(eigen.vragen, [0]);
    });

    test('de pagina openen laat de pc alleen beginnen: geen lijst over de lijn', () async {
      final pcMb = _Mb(60);
      final opPc = ArtiestLiedjesDienst(
        blad: pcMb.blad,
        wie: (_) async => 'mbid',
        map: () => '${map.path}/pc',
        nu: () => nu,
        wacht: _even,
      );
      final antwoorden = <Map<String, dynamic>>[];
      final eigen = _Mb(60);
      final d = dienst(
        eigen,
        pc: (n, g) async {
          final a = await opPc.voorToestel(n, g);
          antwoorden.add(a);
          return a;
        },
      );
      d.warm('X');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(antwoorden, [
        {'begonnen': true},
      ]);
      expect(pcMb.vragen, [0, 40]);
      expect(pcMb.voorrang, [false, false]);
      expect((await klaar(d, 'X')).lijst!.platen, hasLength(60));
      expect(eigen.vragen, isEmpty);
    });

    test('dezelfde halve lijst gaat niet nog eens over de lijn', () async {
      final mb = _Mb(120);
      final opPc = ArtiestLiedjesDienst(
        blad: (id, vanaf) async {
          if (vanaf == 40) mb.wachtOp ??= Completer<void>();
          return mb.blad(id, vanaf);
        },
        wie: (_) async => 'mbid',
        map: () => '${map.path}/pc',
        nu: () => nu,
        wacht: _even,
      );
      opPc.volg('X');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final een = await opPc.voorToestel('X', 0), twee = await opPc.voorToestel('X', 40);
      expect((een['klaar'], een['lijst'] != null), (40, true));
      expect((twee['klaar'], twee['bezig'], twee.containsKey('lijst')), (40, true, false));
      mb.wachtOp!.complete();
    });

    test('valt de pc halverwege weg, dan neemt het toestel over', () async {
      var n = 0;
      final eigen = _Mb(10);
      final s = await klaar(
        dienst(
          eigen,
          pc: (_, _) async {
            if (n++ > 0) return null;
            return {'bezig': true, 'klaar': 5, 'totaal': 10, 'lijst': null};
          },
        ),
      );
      expect(s.lijst!.platen, hasLength(10));
    });
  });
}
