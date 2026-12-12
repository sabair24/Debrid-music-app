/// Na een nummerwissel op een speaker zegt de kaart meteen "speelt".
///
/// Gemeten op 12-12-2026 (reeks Z, kef_einde_meet.js; tijdlijn om de 250 ms): aan het eind van een nummer meldt de KEF
/// "stopped", de pc opent het volgende, en de KEF speelt dat na ~0,4 s. Maar de zonekaart zei nog 8,5 s "stil" op
/// 0:00. De laatste blik had het einde gezien ("stil"), het openen zette dat niet terug, en de eerste [startGrace]
/// (8 s) kijkt de pc niet, om een speaker die nog laadt niet als gestopt te lezen. Op je gsm stond dan een
/// afspeelknop in plaats van pauze, en de tijd stond stil op 0:00. Bij "volgende" na een pauze gebeurde hetzelfde.
///
/// Drie wegen openen een nummer opnieuw en zetten hem daarna weer op pauze, als hij op pauze stond: een andere
/// versie, de DSP en "tussendoor klaar". Die pauze wordt nu onthouden zoals een gewone pauze. Anders las de pc het
/// "stopped" dat een KEF een paar seconden na een pauze zelf meldt als het einde van het nummer, en speelde hij het
/// volgende hardop (zoals op 08-12-2026 bij een gewone pauze, kef_pauze_test.dart).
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
import 'package:debridmusic/lan/zones.dart' show SpeakerStand;
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';

const _t = 1760000000000000; // µs

/// Een KEF zoals in cast.log: speelt na de opdracht, staat aan het eind van een nummer op "stopped" (hij kent geen
/// volgend nummer), en [gestoptNa] na een pauze ook, zonder nummer.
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
    _bij();
    if (stand != 'paused') return;
    beginUs = nu() - stilPlekUs!;
    stand = 'playing';
  }

  @override
  Future<void> seek(Renderer r, Duration to) async {
    _bij();
    if (stand == 'playing') {
      beginUs = nu() - to.inMicroseconds;
    } else {
      stilPlekUs = to.inMicroseconds;
    }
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
    map = Directory.systemTemp.createTempSync('dm_kef_kaart_');
    final library = LibraryStore()..rootPath = map.path;
    library.tracks.addAll([
      for (final n in ['Een', 'Twee', 'Drie', 'Vier'])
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

  /// De KEF speelt [ids] 0, 1 en 2 vanaf het begin.
  ///
  /// Zonder wachttijd na een start ([startGrace] = 0, zoals de andere KEF-toetsen): die meet de app met de echte klok,
  /// en die staat in een toets met nagebootste tijd vrijwel stil, dus 8 s zou elke blik tegenhouden. De fout zit in
  /// het venster tussen het openen en de volgende blik, en dat is er ook zonder wachttijd: de pc kijkt een KEF om de
  /// seconde, dus de toetsen kijken een halve seconde na het openen. In de app duurde dat venster 8,5 s.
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

  SpeakerStand kaart(CastManager cast) => cast.laatsteStanden.firstWhere((s) => s.id == _ls50.id);

  test('DE KERN: na het einde van een nummer zegt de kaart meteen "speelt", niet 8 s "stil" op 0:00', () {
    metKef((fa, cast, kef) {
      // Het nummer is 200 s; het speelde 30 s. Tot net na het einde: de KEF stopt, de pc opent het volgende.
      fa.elapse(const Duration(milliseconds: 170500));
      expect(kef.geopend, hasLength(2), reason: 'het volgende nummer is geopend');
      expect(kef.stand, 'playing');
      final k = kaart(cast);
      expect(k.trackId, ids[1]);
      expect(k.speelt, isTrue, reason: 'de KEF speelt het al: de kaart mag niet "stil" zeggen tot de pc weer kijkt');
      expect(k.positieMs, lessThan(1000), reason: 'het nieuwe nummer, vooraan');
      fa.elapse(const Duration(seconds: 3));
      expect(kaart(cast).speelt, isTrue);
      expect(kaart(cast).positieMs, lessThan(5000), reason: 'het nieuwe nummer, vooraan');
    });
  });

  test('"volgende" na een pauze: de kaart zegt meteen "speelt"', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 10));
      expect(kaart(cast).speelt, isFalse, reason: 'op pauze');
      unawaited(cast.control(_ls50.id, 'next'));
      fa.elapse(const Duration(milliseconds: 500));
      expect(kef.stand, 'playing');
      expect(kaart(cast).trackId, ids[1]);
      expect(kaart(cast).speelt, isTrue, reason: 'het volgende nummer speelt: niet 8 s een afspeelknop op je gsm');
    });
  });

  test('een andere versie op pauze: hij blijft op pauze, de kaart zegt "stil", en als de KEF zelf stopt, '
      'opent de pc niet het volgende nummer', () {
    metKef((fa, cast, kef) {
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(seconds: 2));
      unawaited(cast.wisselVersie(_ls50.id, ids[3]));
      fa.elapse(const Duration(milliseconds: 50));
      expect(kef.geopend, hasLength(2), reason: 'de andere versie is geopend');
      fa.elapse(const Duration(milliseconds: 3500));
      expect(kef.stand, 'paused', reason: 'na het spoelen weer op pauze, zoals je hem had');
      expect(kaart(cast).speelt, isFalse, reason: 'de kaart weet het meteen');
      // De KEF zet zichzelf na een pauze op "stopped" (4 s), en de pc kijkt weer na 8 s.
      fa.elapse(const Duration(seconds: 20));
      expect(kef.geopend, hasLength(2), reason: 'geen volgend nummer: dat "stopped" is de pauze, geen einde');
      expect(kaart(cast).speelt, isFalse);
      expect(kaart(cast).trackId, ids[0], reason: 'nog altijd hetzelfde nummer in de rij');
    });
  });

  test('een andere versie terwijl hij speelt: hij speelt gewoon door', () {
    metKef((fa, cast, kef) {
      unawaited(cast.wisselVersie(_ls50.id, ids[3]));
      fa.elapse(const Duration(seconds: 5));
      expect(kef.stand, 'playing');
      expect(kaart(cast).speelt, isTrue);
      fa.elapse(const Duration(seconds: 20));
      expect(kef.geopend, hasLength(2));
      expect(kaart(cast).speelt, isTrue);
    });
  });

  test('de bron: het openen zet "stil" terug op "speelt", en de drie wegen die weer pauzeren onthouden die pauze', () {
    final bron = File('lib/lan/cast_manager.dart').readAsStringSync();
    expect(bron, contains('if (session.speelt == false) _zag(session, speelt: true);'));
    expect(RegExp(r'await _weerOpPauze\(').allMatches(bron).length, 3,
        reason: 'versie, DSP en tussendoor klaar');
    expect(bron, isNot(contains('if (!speelde) await _voor(s.renderer).pause(s.renderer);')));
    expect(bron, isNot(contains('if (!spelen) await _voor(s.renderer).pause(s.renderer);')));
  });
}
