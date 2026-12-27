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
///
/// Nagemeten op 3.9.801 (kef_einde_meet.js, kef_pauze_meet.js):
/// - De kaart zei meteen "speelt", maar hield de LENGTE van het vorige nummer: die kwam vroeger mee met de omslag
///   naar "speelt" bij de eerste blik na 8 s, en die omslag is er nu niet meer. Elf seconden na de wissel stond
///   "Case Of The Ex" (236 s) nog op 225 s, de lengte van "Caught Up".
/// - Een pauze precies op de wissel: de kaart zei toch 9 s "speelt".
/// - Een pauze 2 s na "volgende": de kaart zei nog 6,9 s "speelt" en de tijd liep door (2,2 → 8,8 s), want een pauze
///   meldde zich niet bij de kaart, en de eerste 8 s na een nieuw nummer kijkt de pc niet.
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
  // Zoals de echte KEF: hij meldt de lengte die hij bij het openen meekreeg.
  int duurUs = 200000000;
  int gestoptNa = 4000000;
  // Houdt het openen op tot de toets het loslaat: om iets te doen terwijl de pc een nummer opent.
  Completer<void>? openWacht;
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
    final w = openWacht;
    if (w != null) await w.future;
    uri = url;
    stand = 'playing';
    beginUs = nu();
    duurUs = duration?.inMicroseconds ?? 200000000;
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
      (position: Duration(microseconds: _plekUs()), duration: Duration(microseconds: duurUs), trackUri: uri);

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
  // De kaart zoals de app hem kreeg: wat [CastManager.bijStand] doorgaf (in de app gaat dat naar zones.zetSpeakers),
  // niet wat [CastManager.laatsteStanden] nu zou uitrekenen.
  SpeakerStand? geleverd;
  const lengte = {'Een': 200, 'Twee': 150, 'Drie': 200, 'Vier': 200};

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
          duration: Duration(seconds: lengte[n]!),
          isFlac: true,
          sizeBytes: 1000,
          sampleRate: 44100,
          bitsPerSample: 16,
        ),
    ]);
    library.rebuildAlbums();
    catalog = LanCatalog(library);
    // Een, Twee, Drie, Vier: Twee is korter, om te zien welke lengte de kaart toont.
    ids = [for (final t in catalog.snapshot().catalog.tracks) t.id]
      ..sort((a, b) => lengte.keys.toList().indexOf(catalog.track(a)!.title) -
          lengte.keys.toList().indexOf(catalog.track(b)!.title));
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
      geleverd = null;
      cast.bijStand = () => geleverd = cast.laatsteStanden.where((s) => s.id == _ls50.id).firstOrNull;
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

  // 27-12-2026: het menu zei bij elk nummer "speelt nu" als je een speaker bediende. Wie dan bij een ander nummer Vinyl
  // koos, kreeg dat nummer op de speaker, midden in wat er speelde.
  test('een versie van een nummer dat hier niet speelt: een zin, en de speaker speelt gewoon door', () {
    metKef((fa, cast, kef) {
      Object? fout;
      unawaited(cast.wisselVersie(_ls50.id, ids[3], nummer: ids[2]).catchError((Object e) => fout = e));
      fa.elapse(const Duration(seconds: 5));
      expect('$fout', contains('Dat nummer speelt hier niet (meer)'));
      expect(kef.geopend, hasLength(1), reason: 'er is niets anders geopend');
      expect(kaart(cast).trackId, ids[0]);
      unawaited(cast.wisselVersie(_ls50.id, ids[3], nummer: ids[0]));
      fa.elapse(const Duration(seconds: 5));
      expect(kef.geopend, hasLength(2), reason: 'het nummer dat speelt: wel');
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

  test('na een nummerwissel draagt de kaart de lengte van het nieuwe nummer, ook nadat de pc weer keek', () {
    metKef((fa, cast, kef) {
      fa.elapse(const Duration(milliseconds: 170500));
      expect(kef.geopend, hasLength(2), reason: 'Twee is geopend');
      expect(geleverd!.trackId, ids[1]);
      expect(geleverd!.duurMs, 150000, reason: 'Twee duurt 150 s; Een, het vorige nummer, 200 s');
      fa.elapse(const Duration(seconds: 3));
      expect(geleverd!.duurMs, 150000, reason: 'ook nadat de pc weer keek: op 3.9.801 bleef de oude lengte staan');
    });
  });

  test('een pauze terwijl de pc het volgende nummer opent: de kaart blijft "stil", de KEF gaat op pauze, '
      'en er gaat niets anders open', () {
    metKef((fa, cast, kef) {
      kef.openWacht = Completer<void>();
      // Tot net na het einde van Een (200 s): de pc zag "stopped" en opent Twee, maar dat openen loopt nog.
      fa.elapse(const Duration(milliseconds: 170200));
      expect(kef.geopend, hasLength(2), reason: 'Twee wordt geopend');
      expect(kef.stand, 'stopped');
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.flushMicrotasks();
      final w = kef.openWacht!;
      kef.openWacht = null;
      w.complete();
      fa.elapse(const Duration(milliseconds: 200));
      expect(geleverd!.trackId, ids[1]);
      expect(geleverd!.speelt, isFalse, reason: 'je drukte op pauze: op 3.9.801 zei de kaart toch 9 s "speelt"');
      fa.elapse(const Duration(seconds: 3));
      expect(kef.stand, 'paused', reason: 'de KEF begon Twee toch; de pc houdt de pauze vast');
      expect(geleverd!.speelt, isFalse);
      fa.elapse(const Duration(seconds: 20));
      expect(kef.geopend, hasLength(2), reason: 'geen Drie: de pauze blijft een pauze');
      expect(geleverd!.speelt, isFalse);
      expect(geleverd!.trackId, ids[1]);
    });
  });

  test('een pauze zet de kaart meteen op "stil", op de plek waar hij was, niet pas bij de volgende blik', () {
    metKef((fa, cast, kef) {
      fa.elapse(const Duration(milliseconds: 400));
      expect(geleverd!.speelt, isTrue);
      unawaited(cast.control(_ls50.id, 'pause'));
      fa.elapse(const Duration(milliseconds: 10));
      expect(kef.stand, 'paused');
      expect(geleverd!.speelt, isFalse, reason: 'de kaart weet het meteen, niet pas als de pc weer kijkt');
      expect(geleverd!.positieMs, inInclusiveRange(29000, 31000), reason: 'waar hij was (30,4 s)');
    });
  });

  // Met de echte klok: de wachttijd na een start ([startGrace], 8 s) meet de app met de echte klok, en de plek op de
  // kaart ook. Zo liep het op 12-12-2026 (kef_pauze_meet.js, geval B).
  test('een pauze in de eerste seconden van een nummer (de pc kijkt dan nog niet): de kaart zegt meteen "stil", '
      'op de plek waar hij was, niet 0:00', () async {
    final kef = _Kef(() => DateTime.now().microsecondsSinceEpoch);
    final cast = CastManager(
      catalog: catalog,
      token: 't',
      port: 47820,
      upnp: UpnpControlPoint(),
      kef: kef,
      startGrace: const Duration(seconds: 8),
      adresVoor: (_) async => '192.168.0.117',
      toeval: Random(1),
    )..kenSpeakersVoorToets([_ls50]);
    SpeakerStand? kaartNu;
    cast.bijStand = () => kaartNu = cast.laatsteStanden.where((s) => s.id == _ls50.id).firstOrNull;
    try {
      await cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(kaartNu!.speelt, isTrue);
      await cast.control(_ls50.id, 'pause');
      expect(kef.stand, 'paused');
      expect(kaartNu!.speelt, isFalse, reason: 'op 3.9.801 nog 6,9 s "speelt", met een tijd die doorliep');
      expect(kaartNu!.positieMs, inInclusiveRange(1000, 3000), reason: 'waar hij was (1,5 s), niet 0:00');
      // Nog eens op pauze (de gsm en de pc na elkaar): de tijd staat stil, dus de plek blijft waar hij was. Die plek is
      // ook waar "verder" begint als de KEF zichzelf stopte, en waar een overname begint. Meer dan 3 s later: een plek
      // die op pauze doortelde, sprong dan zo ver dat de kaart hem ook kreeg.
      final eerst = kaartNu!.positieMs;
      await Future<void>.delayed(const Duration(milliseconds: 3500));
      await cast.control(_ls50.id, 'pause');
      expect(kaartNu!.speelt, isFalse);
      expect((kaartNu!.positieMs - eerst).abs(), lessThan(300), reason: 'op pauze telt de tijd niet door');
    } finally {
      cast.dispose();
    }
  });

  test('de bron: het openen zet "stil" terug op "speelt", en de drie wegen die weer pauzeren onthouden die pauze', () {
    final bron = File('lib/lan/cast_manager.dart').readAsStringSync();
    expect(bron, contains('if (session.speelt == false && !session.gepauzeerd) _zag(session, speelt: true);'));
    expect(RegExp(r'await _weerOpPauze\(').allMatches(bron).length, 3,
        reason: 'versie, DSP en tussendoor klaar');
    expect(bron, isNot(contains('if (!speelde) await _voor(s.renderer).pause(s.renderer);')));
    expect(bron, isNot(contains('if (!spelen) await _voor(s.renderer).pause(s.renderer);')));
  });
}
