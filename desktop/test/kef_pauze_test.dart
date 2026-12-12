/// Pauze op een KEF blijft pauze.
///
/// Saber, 12-12-2026: *"ik duwde op pauze naar de wireless KEF speakers, en die bleef maar hervatten terwijl ik op
/// pauze/stop klikte, hij pakte zelf de controle over als het ware"*. In cast.log (08-12-2026, 19:49–19:50): na elke pauze
/// meldt de KEF eerst "paused", en een paar seconden later zelf "stopped" — plek 0, geen nummer meer. De pc las dat als
/// het einde van het nummer en opende het volgende: vier keer pauze, vier keer speelde er iets nieuws. Nu blijft hij
/// staan; en "verder" opent het nummer opnieuw op de plek waar je pauzeerde, als de KEF het kwijt is.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/kef.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';

const _t = 1760000000000000; // µs

/// Een KEF zoals in cast.log: [gestoptNa] na een pauze staat hij zelf op "stopped", zonder nummer. "Verder" op een
/// KEF zonder nummer doet niets.
class _Kef extends KefBediening {
  _Kef(this.nu);

  final int Function() nu;
  static const duurUs = 200000000;
  static const gestoptNa = 4000000;
  String stand = 'stopped';
  String? uri;
  int beginUs = 0;
  int? stilPlekUs, gepauzeerdOp;
  final geopend = <String>[];
  final gespoeld = <int>[];
  int verder = 0;

  void _bij() {
    if (stand == 'paused' && gepauzeerdOp != null && nu() - gepauzeerdOp! >= gestoptNa) {
      stand = 'stopped';
      uri = null;
      stilPlekUs = 0;
    }
    if (stand == 'playing' && nu() - beginUs >= duurUs) {
      stand = 'stopped';
      stilPlekUs = duurUs;
    }
  }

  int _plekUs() {
    _bij();
    return stand == 'playing' ? nu() - beginUs : (stilPlekUs ?? 0);
  }

  @override
  Future<void> playUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async {
    geopend.add(url);
    uri = url;
    stand = 'playing';
    beginUs = nu();
  }

  @override
  Future<void> setNextUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async {}

  @override
  Future<void> pause(Renderer r) async {
    _bij();
    if (stand != 'playing') return;
    stilPlekUs = nu() - beginUs;
    stand = 'paused';
    gepauzeerdOp = nu();
  }

  @override
  Future<void> play(Renderer r) async {
    verder++;
    _bij();
    if (stand != 'paused') return; // zonder nummer valt er niets te hervatten
    beginUs = nu() - stilPlekUs!;
    stand = 'playing';
  }

  @override
  Future<void> seek(Renderer r, Duration to) async {
    gespoeld.add(to.inSeconds);
    beginUs = nu() - to.inMicroseconds;
  }

  @override
  Future<void> stop(Renderer r) async {
    stand = 'stopped';
    uri = null;
  }

  @override
  Future<int?> getVolume(Renderer r) async => 21;

  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async =>
      (position: Duration(microseconds: _plekUs()), duration: const Duration(microseconds: duurUs), trackUri: uri);

  @override
  Future<TransportState?> transportState(Renderer r) async {
    _bij();
    return TransportState(switch (stand) { 'playing' => 'PLAYING', 'paused' => 'PAUSED_PLAYBACK', _ => 'STOPPED' });
  }
}

final _ls50 = kefRenderer(host: '192.168.0.100', naam: 'LS50 Wireless II-1729d5', model: 'SP4025');

void main() {
  late Directory map;
  late LanCatalog catalog;
  late List<String> ids;

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_kef_pauze_');
    final library = LibraryStore()..rootPath = map.path;
    library.tracks.addAll([
      for (final n in ['Een', 'Twee', 'Drie'])
        Track(
          path: '${map.path}/A/Album/$n.flac',
          title: n,
          artist: 'A',
          album: 'Album',
          trackNo: 1,
          duration: const Duration(seconds: 200),
          isFlac: true,
          sizeBytes: 1000,
          sampleRate: 44100,
          bitsPerSample: 16,
        ),
    ]);
    library.rebuildAlbums();
    catalog = LanCatalog(library);
    ids = [for (final t in catalog.snapshot().catalog.tracks) t.id];
  });

  tearDown(() {
    catalog.dispose();
    map.deleteSync(recursive: true);
  });

  void metKef(void Function(FakeAsync fa, CastManager cast, _Kef kef) doe) {
    fakeAsync((fa) {
      int nu() => _t + fa.elapsed.inMicroseconds;
      final kef = _Kef(nu);
      final cast = CastManager(
        catalog: catalog,
        token: 't',
        port: 47820,
        upnp: UpnpControlPoint(),
        kef: kef,
        startGrace: Duration.zero,
        klokUs: nu,
        adresVoor: (_) async => '192.168.0.117',
        toeval: Random(1),
      )..kenSpeakersVoorToets([_ls50]);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 0, alsZone: true));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 30));
      expect(kef.geopend, hasLength(1));
      doe(fa, cast, kef);
      cast.dispose();
      fa.flushTimers(flushPeriodicTimers: false);
    });
  }

  test('DE KERN: pauze, de KEF stopt zelf — de pc schuift niet door; "verder" speelt hetzelfde nummer vanaf de pauze', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(minutes: 2));
      expect(kef.stand, 'stopped', reason: 'de KEF stopte zelf, zoals in cast.log');
      expect(kef.geopend, hasLength(1), reason: 'geen volgend nummer: jij pauzeerde');

      unawaited(cast.control(_ls50.id, 'play'));
      fa.elapse(const Duration(seconds: 5));
      expect(kef.geopend, hasLength(2), reason: 'opnieuw geopend, want de KEF had geen nummer meer');
      expect(kef.geopend[1], kef.geopend[0], reason: 'hetzelfde nummer, niet het volgende');
      expect(kef.gespoeld, [30], reason: 'naar waar je pauzeerde');
      expect(kef.stand, 'playing');
    });
  });

  test('pauze en meteen verder (de KEF had nog niet gestopt): gewoon hervatten, niets opnieuw openen', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 2));
      unawaited(cast.control(_ls50.id, 'play'));
      fa.elapse(const Duration(seconds: 10));
      expect(kef.verder, 1);
      expect(kef.geopend, hasLength(1));
      expect(kef.stand, 'playing');
    });
  });

  test('na verder telt een "stopped" weer als einde: het volgende nummer opent', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 1));
      unawaited(cast.control(_ls50.id, 'play'));
      // Het nummer is 200 s; het speelde 30 s.
      fa.elapse(const Duration(seconds: 175));
      expect(kef.geopend, hasLength(2));
      expect(kef.geopend[1], isNot(kef.geopend[0]), reason: 'nu was het echt het einde');
    });
  });

  test('volgende na een pauze speelt het volgende nummer, en vergeet de pauze', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 10));
      unawaited(cast.control(_ls50.id, 'next'));
      fa.elapse(const Duration(seconds: 5));
      expect(kef.geopend, hasLength(2));
      expect(kef.stand, 'playing');
      // Speelt hij nu uit, dan schuift hij gewoon door.
      fa.elapse(const Duration(seconds: 200));
      expect(kef.geopend, hasLength(3));
    });
  });
}
