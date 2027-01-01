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

  /// Zoals de KEF op 12-12-2026: een pauze vlak na het spoelen (binnen twee seconden) negeert hij.
  bool negeertPauzeNaSpoelen = false;

  /// Zoals de Sonos Amp op 12-12-2026: "Pause" op een speaker die stilstaat, weigert hij (HTTP 500).
  bool weigertPauzeAlsStil = false;
  bool weigertAltijd = false;

  /// Zoveel pauzes nog negeren (en gewoon doorspelen).
  int negeerPauzes = 0;

  /// Zoveel keer spoelen nog negeren (zoals een Sonos tijdens het laden).
  int negeerSpoelen = 0;
  int spoeldeOpUs = -1 << 62;

  /// De tv ging aan: hij staat op de optische ingang en geeft het geluid van de tv (31-12-2026, 14:13).
  bool opDeTv = false;
  int pauzes = 0;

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
    opDeTv = false; // spelen zet hem terug op het netwerk ([KefApi.speel])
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
    pauzes++;
    if (weigertAltijd) throw const HttpException('Speaker refused Pause (HTTP 500)');
    _bij();
    if (stand != 'playing') {
      if (weigertPauzeAlsStil) throw const HttpException('Speaker refused Pause (HTTP 500)');
      return;
    }
    if (negeertPauzeNaSpoelen && nu() - spoeldeOpUs < 2000000) return;
    if (negeerPauzes > 0) {
      negeerPauzes--;
      return;
    }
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
    if (negeerSpoelen > 0) {
      negeerSpoelen--;
      return;
    }
    spoeldeOpUs = nu();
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
      opDeTv
          ? (position: null, duration: Duration.zero, trackUri: null)
          : (position: Duration(microseconds: _plekUs()), duration: const Duration(microseconds: duurUs), trackUri: uri);

  @override
  Future<TransportState?> transportState(Renderer r) async {
    if (opDeTv) return const TransportState(kAndereBron);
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

  test('DE KERN 12-12 (2): pauze vlak na het spoelen van een overdracht — de KEF negeert hem; de pc kijkt na en pauzeert opnieuw',
      () {
    fakeAsync((fa) {
      int nu() => _t + fa.elapsed.inMicroseconds;
      final kef = _Kef(nu)..negeertPauzeNaSpoelen = true;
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
      // Een overdracht: beginnen op 100 s (de pc spoelt na het laden, na [CastManager.spoelEerst]).
      unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 0, alsZone: true, vanafMs: 100000));
      fa.flushMicrotasks();
      fa.elapse(const Duration(milliseconds: 1600));
      expect(kef.gespoeld, isNotEmpty, reason: 'gespoeld naar de plek van de overdracht');
      // Eén seconde later: pauze. De KEF negeert hem.
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(milliseconds: 500));
      expect(kef.stand, 'playing', reason: 'zoals om 11:12:21: hij speelde gewoon door');
      fa.elapse(const Duration(seconds: 3));
      expect(kef.stand, 'paused', reason: 'na twee seconden nagekeken en opnieuw gepauzeerd');
      expect(kef.pauzes, 2);
      fa.elapse(const Duration(seconds: 60));
      expect(kef.geopend, hasLength(1), reason: 'en daarna blijft het pauze (stopt hij zelf, dan geen volgend nummer)');
      expect(kef.pauzes, 2);
      cast.dispose();
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('een geschudde rij blijft geschud op de speaker (shuffle_via_speaker_test.dart)', () {
    fakeAsync((fa) {
      int nu() => _t + fa.elapsed.inMicroseconds;
      final cast = CastManager(
        catalog: catalog,
        token: 't',
        port: 47820,
        upnp: UpnpControlPoint(),
        kef: _Kef(nu),
        startGrace: Duration.zero,
        klokUs: nu,
        adresVoor: (_) async => '192.168.0.117',
        toeval: Random(1),
      )..kenSpeakersVoorToets([_ls50]);
      expect(cast.isGeschud(_ls50.id), isFalse);
      unawaited(cast.play(_ls50.id, [ids[2], ids[0], ids[1]], 0, alsZone: true, geschud: true));
      fa.elapse(const Duration(seconds: 5));
      expect(cast.isGeschud(_ls50.id), isTrue);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 0, alsZone: true));
      fa.elapse(const Duration(seconds: 5));
      expect(cast.isGeschud(_ls50.id), isFalse);
      cast.dispose();
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('pauze op een speaker die al stilstaat (en "Pause" dan weigert), is geen fout', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'stop'));
      fa.flushMicrotasks();
      kef.weigertPauzeAlsStil = true;
      Object? fout;
      cast.control(_ls50.id, 'pause').catchError((Object e) => fout = e);
      fa.flushMicrotasks();
      expect(fout, isNull, reason: 'hij stond al stil: dat is wat pauze wilde');
    });
  });

  test('maar weigert een spelende speaker de pauze, dan hoort de vrager dat', () {
    metKef((fa, cast, kef) {
      expect(kef.stand, 'playing');
      kef.weigertAltijd = true;
      Object? fout;
      cast.control(_ls50.id, 'pause').catchError((Object e) => fout = e);
      fa.flushMicrotasks();
      expect(fout, isA<HttpException>());
    });
  });

  test('speelt hij het geluid van de tv (HDMI), dan zegt de fout dat, en niet "antwoordt niet"', () {
    metKef((fa, cast, kef) {
      kef.weigertAltijd = true;
      kef.uri = 'x-sonos-htastream:RINCON_X01400:spdif';
      Object? fout;
      cast.control(_ls50.id, 'pause').catchError((Object e) => fout = e);
      fa.flushMicrotasks();
      expect(fout, isA<StateError>());
      expect((fout! as StateError).message, contains('geluid van de tv'));
    });
  });

  group('de tv neemt de KEF over (31-12-2026)', () {
    bool speelt(CastManager cast) => cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id).speelt;

    test('DE KERN: gepauzeerd, en dan de tv — de kaart zegt niet "speelt"; "verder" haalt hem terug op de plek', () {
      metKef((fa, cast, kef) {
        unawaited(cast.control(_ls50.id, 'pause'));
        fa.elapse(const Duration(minutes: 2));
        kef.opDeTv = true;
        fa.elapse(const Duration(minutes: 10));
        expect(speelt(cast), isFalse);
        expect(kef.geopend, hasLength(1), reason: 'de tv speelt: afblijven');

        unawaited(cast.control(_ls50.id, 'play'));
        fa.elapse(const Duration(seconds: 5));
        expect(kef.geopend, hasLength(2));
        expect(kef.geopend[1], kef.geopend[0]);
        expect(kef.gespoeld, [30]);
        expect(speelt(cast), isTrue);
      });
    });

    test('de tv gaat aan midden in een nummer: niet doorschuiven, ook niet als de tv later uitgaat', () {
      metKef((fa, cast, kef) {
        kef.opDeTv = true;
        fa.elapse(const Duration(minutes: 10));
        expect(speelt(cast), isFalse);
        expect(kef.geopend, hasLength(1));
        // De tv uit: hij staat weer op het netwerk, zonder nummer.
        kef
          ..opDeTv = false
          ..stand = 'stopped'
          ..uri = null;
        fa.elapse(const Duration(minutes: 5));
        expect(kef.geopend, hasLength(1), reason: 'niemand vroeg muziek');
        expect(speelt(cast), isFalse);

        unawaited(cast.control(_ls50.id, 'play'));
        fa.elapse(const Duration(seconds: 5));
        expect(kef.geopend, hasLength(2));
        expect(kef.geopend[1], kef.geopend[0], reason: 'hetzelfde nummer');
        expect(kef.gespoeld.single, inInclusiveRange(29, 32), reason: 'waar de tv hem wegnam');
      });
    });
  });

  test('negeert hij de pauze twee keer, dan een derde keer (en daarna niet meer)', () {
    metKef((fa, cast, kef) {
      kef.negeerPauzes = 2;
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(milliseconds: 2500));
      expect(kef.stand, 'playing');
      fa.elapse(const Duration(seconds: 2));
      expect(kef.stand, 'paused', reason: 'de derde keer kwam aan');
      expect(kef.pauzes, 3);
      fa.elapse(const Duration(seconds: 20));
      expect(kef.pauzes, 3);
    });
  });

  group('starten op een plek (overdracht naar een speaker)', () {
    void startOp(int vanafMs, void Function(FakeAsync fa, CastManager cast, _Kef kef) doe, {int negeer = 0}) {
      fakeAsync((fa) {
        int nu() => _t + fa.elapsed.inMicroseconds;
        final kef = _Kef(nu)..negeerSpoelen = negeer;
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
        unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 0, alsZone: true, vanafMs: vanafMs));
        fa.flushMicrotasks();
        doe(fa, cast, kef);
        cast.dispose();
        fa.flushTimers(flushPeriodicTimers: false);
      });
    }

    test('de kaart staat meteen op de plek, ook vóór het spoelen (niet 0:00)', () {
      startOp(100000, (fa, cast, kef) {
        final kaart = cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id);
        expect(kaart.positieMs, 100000);
        expect(kef.gespoeld, isEmpty, reason: 'nog niet gespoeld');
        fa.elapse(const Duration(seconds: 3));
        expect(cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id).positieMs, inInclusiveRange(100500, 104000),
            reason: 'en daarna gewoon verder');
        unawaited(cast.control(_ls50.id, 'next'));
        fa.elapse(const Duration(milliseconds: 500));
        expect(cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id).positieMs, lessThan(3000),
            reason: 'het volgende nummer begint gewoon bij 0, niet op de plek van de overdracht');
      });
    });

    test('DE KERN 12-12: na 0,6 s op de plek — niet pas na 3 s (die hoorde je van het begin)', () {
      startOp(100000, (fa, cast, kef) {
        fa.elapse(const Duration(milliseconds: 700));
        expect(kef.gespoeld, [101], reason: 'naar waar de bron nu is (100 s plus 0,6 s, op een seconde)');
        final kaart = cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id);
        expect(kaart.positieMs, inInclusiveRange(100500, 102000), reason: 'de kaart weet het meteen');
        fa.elapse(const Duration(seconds: 5));
        expect(kef.gespoeld, [101], reason: 'hij stond er: niet nog eens');
      });
    });

    test('negeert hij het spoelen (een Sonos tijdens het laden), dan ziet de pc dat en spoelt hij opnieuw', () {
      startOp(100000, negeer: 1, (fa, cast, kef) {
        fa.elapse(const Duration(milliseconds: 700));
        expect(kef.gespoeld, hasLength(1));
        fa.elapse(const Duration(milliseconds: 1300));
        expect(kef.gespoeld, [101, 102], reason: 'nagekeken na 1,2 s: op 2 s in plaats van 102 s');
        fa.elapse(const Duration(seconds: 10));
        expect(kef.gespoeld, hasLength(2));
      });
    });

    test('hoogstens drie keer', () {
      startOp(100000, negeer: 99, (fa, cast, kef) {
        fa.elapse(const Duration(seconds: 20));
        expect(kef.gespoeld, hasLength(kSpoelPogingen));
      });
    });

    test('spoelen op de speaker: de kaart staat meteen op de nieuwe plek', () {
      startOp(0, (fa, cast, kef) {
        fa.elapse(const Duration(seconds: 6));
        unawaited(cast.control(_ls50.id, 'seek', value: 60));
        fa.flushMicrotasks();
        final kaart = cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id);
        expect(kaart.positieMs, 60000, reason: '12-12-2026: de KEF stond op 1:00, de kaart zei nog 0:06');
      });
    });
  });

  test('een pauze die wel aankwam, stuurt de pc niet opnieuw', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 10));
      expect(kef.pauzes, 1);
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
