/// Een speaker telt mee als beluisterd, net als een toestel (Saber, 23-12-2026: speakers en tv tellen volledig mee in zijn
/// smaak). Tot dan meldde de pc voor de KEF, de Move en de Nest Mini alleen dat een nummer opende.
///
/// De helft van het nummer of twee minuten, opgetelde luistertijd, één keer per beurt; spoelen en pauze zijn geen luisteren.
library;

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/kef.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';

const _t0 = 1760000000000000; // µs

String _id(String? u) => u == null ? '-' : RegExp(r'/stream/([^/.?]+)').firstMatch(u)?.group(1) ?? u;

/// Een Sonos zoals de Move: ~0,4 s na openen begint hij; een nummer duurt 20 s; staat er een volgende klaar (SetNext),
/// dan gaat hij daar naadloos naartoe — ook als dat hetzelfde adres is — anders staat hij op STOPPED. Hij meldt hele
/// seconden.
class _Sonos extends UpnpControlPoint {
  _Sonos(this.nu);
  final int Function() nu;
  static const duurUs = 20000000;
  int beginUs = 0;
  String? uri, volgende;
  final opdrachten = <String>[];

  /// Het nummer dat hij nu speelt, en wat hij klaar heeft (id uit de URL).
  String get speelt => _id(uri);
  String? get klaar => volgende == null ? null : _id(volgende);
  int get geopend => opdrachten.where((o) => o.startsWith('open ')).length;

  int _p() {
    var p = nu() - beginUs;
    if (p >= duurUs && volgende != null) {
      beginUs += duurUs;
      uri = volgende;
      volgende = null;
      p = nu() - beginUs;
    }
    return p;
  }

  bool get _gestopt => uri != null && volgende == null && nu() - beginUs >= duurUs;

  @override
  Future<List<Renderer>> discover({Duration timeout = const Duration(seconds: 3)}) async => const [];
  @override
  Future<void> playUrl(Renderer r, String url,
      {required String title, required String artist, required String album, required String mime, String? artUrl, Duration? duration}) async {
    opdrachten.add('open ${_id(url)}');
    uri = url;
    volgende = null;
    beginUs = nu() + 400000;
  }

  @override
  Future<void> setNextUrl(Renderer r, String url,
      {required String title, required String artist, required String album, required String mime, String? artUrl, Duration? duration}) async {
    volgende = url;
  }

  @override
  Future<void> wisVolgende(Renderer r) async {
    opdrachten.add('wis volgende');
    volgende = null;
  }

  @override
  Future<void> pause(Renderer r) async => opdrachten.add('pause');
  @override
  Future<void> stop(Renderer r) async => opdrachten.add('stop');
  @override
  Future<void> play(Renderer r) async => opdrachten.add('play');
  @override
  Future<int?> getVolume(Renderer r) async => 30;
  @override
  Future<void> setVolume(Renderer r, int volume) async => opdrachten.add('volume $volume');
  @override
  Future<void> seek(Renderer r, Duration to) async => opdrachten.add('spoel ${to.inSeconds}');
  @override
  Future<List<({String leider, List<String> leden})>?> sonosGroepen(Renderer eender) async => const [];
  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async {
    final p = _p();
    return (position: Duration(seconds: (p < 0 ? 0 : p) ~/ 1000000), duration: const Duration(seconds: 20), trackUri: uri);
  }

  @override
  Future<TransportState?> transportState(Renderer r) async {
    _p();
    return TransportState(_gestopt ? 'STOPPED' : 'PLAYING');
  }
}

/// Een KEF: kent geen volgend nummer (SetNext doet niets); ~0,3 s na openen begint hij, na 20 s staat hij op "stopped"
/// en blijft hij op zijn laatste plek staan. Per speaker, zodat er ook een tweede KEF kan meespelen.
class _Kef extends KefBediening {
  _Kef(this.nu);
  final int Function() nu;
  static const duurUs = 20000000;
  final beginUs = <String, int>{};
  final uri = <String, String>{};
  final stil = <String>{};

  /// Hoe lang hij er na de opdracht over doet om te beginnen (µs), per speaker.
  final aanloopUs = <String, int>{};

  /// Meldt hij geen plek meer als hij aan het eind stilstaat (wat de echte doet, is niet gemeten)?
  bool plekWegAlsKlaar = false;

  /// Wat hij opende, als "renderer-id nummer-id", en wanneer (µs).
  final geopend = <String>[];
  final geopendOp = <int>[];

  int _p(Renderer r) => (nu() - (beginUs[r.id] ?? nu())).clamp(0, duurUs);
  bool _klaar(Renderer r) => uri.containsKey(r.id) && nu() - beginUs[r.id]! >= duurUs;
  bool _speelt(Renderer r) => uri.containsKey(r.id) && !stil.contains(r.id) && !_klaar(r);

  @override
  Future<void> playUrl(Renderer renderer, String url,
      {required String title, required String artist, required String album, required String mime, String? artUrl, Duration? duration}) async {
    geopend.add('${renderer.id} ${_id(url)}');
    geopendOp.add(nu());
    uri[renderer.id] = url;
    stil.remove(renderer.id);
    beginUs[renderer.id] = nu() + (aanloopUs[renderer.id] ?? 300000);
  }

  @override
  Future<int?> getVolume(Renderer r) async => 21;
  @override
  Future<void> setVolume(Renderer r, int volume) async {}
  @override
  Future<void> seek(Renderer r, Duration to) async => beginUs[r.id] = nu() - to.inMicroseconds;
  @override
  Future<void> pause(Renderer r) async => stil.add(r.id);
  @override
  Future<void> play(Renderer r) async => stil.remove(r.id);
  @override
  Future<void> stop(Renderer r) async => stil.add(r.id);
  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async => (
        position: plekWegAlsKlaar && _klaar(r) ? null : Duration(milliseconds: _p(r) ~/ 1000),
        duration: const Duration(microseconds: duurUs),
        trackUri: uri[r.id]
      );
  @override
  Future<TransportState?> transportState(Renderer r) async => TransportState(_speelt(r) ? 'PLAYING' : 'STOPPED');
}

const _move = Renderer(
    id: '192.168.0.188',
    name: 'Sonos Move',
    host: '192.168.0.188',
    avTransportUrl: 'http://192.168.0.188:1400/av',
    manufacturer: 'Sonos, Inc.',
    udn: 'RINCON_MOVE');
final _ls50 = kefRenderer(host: '192.168.0.100', naam: 'LS50 Wireless II-1729d5', model: 'SP4025');
final _ls50b = kefRenderer(host: '192.168.0.101', naam: 'LS50 Wireless II-tweede', model: 'SP4025');

void main() {
  late Directory map;
  late LanCatalog catalog;
  late List<String> ids; // Drie, Een, Twee, Vier (zonder lengte)

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_herhalen_spk_');
    final library = LibraryStore()..rootPath = map.path;
    library.tracks.addAll([
      for (final n in ['Een', 'Twee', 'Drie'])
        Track(
          path: '${map.path}/A/Album/$n.flac',
          title: n,
          artist: 'A',
          album: 'Album',
          trackNo: 1,
          duration: const Duration(seconds: 20),
          isFlac: true,
          sizeBytes: 1000,
          sampleRate: 44100,
          bitsPerSample: 16,
        ),
      // Zonder gekende lengte: dan oordeelt "is de muziek gewisseld?" zonder plek ja ([muziekIsGewisseld]).
      Track(path: '${map.path}/A/Album/Vier.flac', title: 'Vier', artist: 'A', album: 'Album', trackNo: 4, isFlac: true),
    ]);
    library.rebuildAlbums();
    catalog = LanCatalog(library);
    ids = [for (final t in catalog.snapshot().catalog.tracks) t.id];
    ids.sort((x, y) => catalog.track(x)!.title.compareTo(catalog.track(y)!.title));
  });

  tearDown(() {
    catalog.dispose();
    map.deleteSync(recursive: true);
  });

  CastManager maak(FakeAsync fa, {UpnpControlPoint? upnp, KefBediening? kef}) {
    int nu() => _t0 + fa.elapsed.inMicroseconds;
    return CastManager(
      catalog: catalog,
      token: 't',
      port: 47820,
      upnp: upnp ?? UpnpControlPoint(),
      kef: kef,
      startGrace: Duration.zero,
      klokUs: nu,
      adresVoor: (_) async => '192.168.0.117',
    )..kenSpeakersVoorToets([_move, _ls50, _ls50b]);
  }

  void klaar(FakeAsync fa, CastManager cast) {
    cast.dispose();
    fa.flushTimers(flushPeriodicTimers: false);
  }

  test('DE KERN: halverwege telt hij, één keer, en het volgende nummer telt apart', () {
    fakeAsync((fa) {
      final cast = maak(fa, kef: _Kef(() => _t0 + fa.elapsed.inMicroseconds));
      final gehoord = <String>[];
      cast.bijGehoord = (id, speaker) => gehoord.add('$speaker $id');
      unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 7));
      expect(gehoord, isEmpty, reason: '7 van de 20 seconden');
      fa.elapse(const Duration(seconds: 8));
      expect(gehoord, ['${_ls50.id} ${ids[0]}']);
      fa.elapse(const Duration(seconds: 25));
      expect(gehoord, ['${_ls50.id} ${ids[0]}', '${_ls50.id} ${ids[1]}']);
      klaar(fa, cast);
    });
  });

  test('de Move, die zelf doorgaat naar het volgende: elk nummer één keer', () {
    fakeAsync((fa) {
      final cast = maak(fa, upnp: _Sonos(() => _t0 + fa.elapsed.inMicroseconds));
      final gehoord = <String>[];
      cast.bijGehoord = (id, speaker) => gehoord.add(id);
      unawaited(cast.play(_move.id, [ids[0], ids[1], ids[2]], 0, alsZone: true));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 75));
      expect(gehoord, [ids[0], ids[1], ids[2]]);
      klaar(fa, cast);
    });
  });

  test('spoelen is geen luisteren', () {
    fakeAsync((fa) {
      final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, kef: kef);
      final gehoord = <String>[];
      cast.bijGehoord = (id, speaker) => gehoord.add(id);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 3));
      unawaited(kef.seek(_ls50, const Duration(seconds: 15)));
      fa.elapse(const Duration(seconds: 4));
      expect(gehoord, isEmpty, reason: 'zeven seconden geluisterd, niet negentien');
      klaar(fa, cast);
    });
  });

  test('pauze is geen luisteren', () {
    fakeAsync((fa) {
      final kef = _KefPauze(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, kef: kef);
      final gehoord = <String>[];
      cast.bijGehoord = (id, speaker) => gehoord.add(id);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 5));
      kef.vast = 5;
      fa.elapse(const Duration(seconds: 60));
      expect(gehoord, isEmpty);
      klaar(fa, cast);
    });
  });

  test('speelt een toestel via de speaker (geen zone), dan telt het toestel zelf', () {
    fakeAsync((fa) {
      final cast = maak(fa, kef: _Kef(() => _t0 + fa.elapsed.inMicroseconds));
      final gehoord = <String>[];
      cast.bijGehoord = (id, speaker) => gehoord.add(id);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0));
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 18));
      expect(gehoord, isEmpty);
      klaar(fa, cast);
    });
  });
}

/// Een KEF die op één plek blijft staan zolang [vast] gezet is.
class _KefPauze extends _Kef {
  _KefPauze(super.nu);
  int? vast;
  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async {
    final p = await super.positionInfo(r);
    final v = vast;
    return v == null || p == null ? p : (position: Duration(seconds: v), duration: p.duration, trackUri: p.trackUri);
  }

  @override
  Future<TransportState?> transportState(Renderer r) async =>
      vast == null ? await super.transportState(r) : const TransportState('PAUSED_PLAYBACK');
}
