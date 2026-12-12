/// Herhalen op een speaker (Saber, 12-12-2026: "1 ja" op "Herhalen werkt nu niet op de KEF of de Move. Wil je dat het
/// daar ook werkt?").
///
/// Reeks X van de zoneproef zag het op 3.9.801 en 3.9.802: de pc herhaalde alles, de muziek ging naar de KEF en daarna
/// naar de Mac — en de KEF zei "off", de Mac ook. Een speaker kende geen herhalen: de knop gaf "Dat kan nog niet op een
/// speaker", een overdracht liet het vallen, en de stand van een speaker zei altijd 'off'.
///
/// Wat hier vastligt: één nummer herhalen speelt het opnieuw (de Move naadloos, want hij krijgt hetzelfde nummer als
/// volgende; de KEF kent geen volgende, daar opent de pc het opnieuw); alles herhalen begint na het laatste weer bij het
/// eerste; zonder herhalen houdt hij op zoals altijd. Volgende gaat één verder, ook bij één nummer herhalen (zoals op een
/// toestel). Herhalen blijft staan bij een nieuwe rij, zoals de knop op een toestel; een radio herhaalt niet. Wie via de
/// pc meespeelt, begint mee opnieuw. En de stand van een speaker draagt het, zodat het meereist.
library;

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/kef.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/lan/zones.dart';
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

  group('de Move (zet zelf het volgende klaar)', () {
    test('DE KERN: één nummer herhalen — hij speelt het naadloos opnieuw, en de zone blijft op dat nummer', () {
      fakeAsync((fa) {
        final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, upnp: sonos);
        final geteld = <String>[];
        cast.bijGeopend = (id, speaker) => geteld.add(id);
        unawaited(cast.play(_move.id, [ids[0], ids[1], ids[2]], 0, alsZone: true, herhaal: 'one'));
        fa.flushMicrotasks();
        expect(cast.herhaalVan(_move.id), 'one');
        expect(sonos.klaar, ids[0], reason: 'hetzelfde nummer staat klaar als volgende');
        for (final na in [26, 46, 66]) {
          fa.elapse(Duration(seconds: na == 26 ? 26 : 20));
          expect(sonos.speelt, ids[0], reason: 'na $na s');
          expect(cast.rijVan(_move.id)!.index, 0, reason: 'na $na s');
          expect(cast.laatsteStanden.single.trackId, ids[0]);
          expect(sonos.klaar, ids[0], reason: 'na $na s: weer klaargezet voor de volgende keer');
        }
        expect(sonos.geopend, 1, reason: 'niet opnieuw geopend: hij deed het zelf, zonder gat');
        expect(geteld, [ids[0], ids[0], ids[0], ids[0]],
            reason: 'elke keer telt als geopend, zoals op een toestel (voor het schudden met elkaar)');
        klaar(fa, cast);
      });
    });

    test('alles herhalen: na het laatste het eerste', () {
      fakeAsync((fa) {
        final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, upnp: sonos);
        unawaited(cast.play(_move.id, [ids[0], ids[1]], 1, alsZone: true, herhaal: 'all'));
        fa.flushMicrotasks();
        expect(sonos.klaar, ids[0]);
        fa.elapse(const Duration(seconds: 26));
        expect(sonos.speelt, ids[0]);
        expect(cast.rijVan(_move.id)!.index, 0);
        expect(sonos.klaar, ids[1], reason: 'en daarna gewoon verder in de rij');
        klaar(fa, cast);
      });
    });

    test('DE GRENS: zonder herhalen houdt hij op na het laatste, zoals altijd', () {
      fakeAsync((fa) {
        final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, upnp: sonos);
        unawaited(cast.play(_move.id, [ids[0], ids[1]], 1, alsZone: true));
        fa.flushMicrotasks();
        expect(cast.herhaalVan(_move.id), 'off');
        expect(sonos.klaar, isNull);
        fa.elapse(const Duration(seconds: 30));
        expect(cast.rijVan(_move.id), isNull, reason: 'de rij is op');
        expect(sonos.geopend, 1);
        klaar(fa, cast);
      });
    });

    test('herhalen omzetten zet het volgende opnieuw klaar; uit op het laatste nummer haalt het weer weg', () {
      fakeAsync((fa) {
        final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, upnp: sonos);
        unawaited(cast.play(_move.id, [ids[0], ids[1]], 0, alsZone: true));
        fa.flushMicrotasks();
        expect(sonos.klaar, ids[1]);
        unawaited(cast.zetHerhaal(_move.id, 'one'));
        fa.flushMicrotasks();
        expect(sonos.klaar, ids[0]);
        unawaited(cast.zetHerhaal(_move.id, 'off'));
        fa.flushMicrotasks();
        expect(sonos.klaar, ids[1]);
        // Op het laatste nummer: alles herhalen zet het eerste klaar; weer uit haalt het weg, anders speelt hij het toch
        // en staat de zone op een ander nummer dan er klinkt.
        unawaited(cast.control(_move.id, 'next'));
        fa.flushMicrotasks();
        expect(sonos.klaar, isNull);
        unawaited(cast.zetHerhaal(_move.id, 'all'));
        fa.flushMicrotasks();
        expect(sonos.klaar, ids[0]);
        unawaited(cast.zetHerhaal(_move.id, 'off'));
        fa.flushMicrotasks();
        expect(sonos.klaar, isNull);
        expect(sonos.opdrachten, contains('wis volgende'));
        fa.elapse(const Duration(seconds: 30));
        expect(cast.rijVan(_move.id), isNull, reason: 'hij hield op na het laatste');
        klaar(fa, cast);
      });
    });
  });

  group('de KEF (kent geen volgende: de pc opent het)', () {
    test('DE KERN: één nummer herhalen opent hetzelfde nummer opnieuw, telkens even snel na het einde', () {
      fakeAsync((fa) {
        final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, kef: kef);
        unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 0, alsZone: true, herhaal: 'one'));
        fa.flushMicrotasks();
        for (var ronde = 2; ronde <= 3; ronde++) {
          while (kef.geopend.length < ronde && fa.elapsed < Duration(seconds: 23 * ronde)) {
            fa.elapse(const Duration(milliseconds: 10));
          }
          expect(kef.geopend, hasLength(ronde));
          // Het einde van de vorige ronde: zijn begin (open plus aanloop) plus de lengte.
          final einde = kef.geopendOp[ronde - 2] + 300000 + _Kef.duurUs;
          expect((kef.geopendOp[ronde - 1] - einde) ~/ 1000, lessThanOrEqualTo(150),
              reason: 'ronde $ronde: het einde werd opnieuw van dichtbij bewaakt (anders tot een seconde stilte)');
          expect(cast.laatsteStanden.single.positieMs, lessThan(1000), reason: 'ronde $ronde: de kaart meteen op nul');
          expect(cast.rijVan(_ls50.id)!.index, 0);
        }
        expect(kef.geopend.toSet(), {'${_ls50.id} ${ids[0]}'});
        klaar(fa, cast);
      });
    });

    test('ook als de KEF aan het eind geen plek meer meldt: één keer opnieuw, niet "zelf doorgegaan"', () {
      fakeAsync((fa) {
        final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds)..plekWegAlsKlaar = true;
        final cast = maak(fa, kef: kef);
        final geteld = <String>[];
        cast.bijGeopend = (id, speaker) => geteld.add(id);
        // "Vier" heeft geen gekende lengte: zonder plek zegt [muziekIsGewisseld] dan ja. Hetzelfde adres staat "klaar"
        // (een KEF doet er niets mee), en de KEF leek zelf opnieuw begonnen — een beurt te veel.
        unawaited(cast.play(_ls50.id, [ids[3], ids[0]], 0, alsZone: true, herhaal: 'one'));
        fa.flushMicrotasks();
        unawaited(cast.groepeer(_ls50.id, [_ls50b.id]));
        fa.elapse(const Duration(seconds: 23));
        expect(kef.geopend.where((g) => g == '${_ls50.id} ${ids[3]}'), hasLength(2));
        expect(kef.geopend.where((g) => g == '${_ls50b.id} ${ids[3]}'), hasLength(2),
            reason: 'de volger één keer opnieuw, niet twee keer (een tweede "beurt" die er geen was)');
        expect(geteld, [ids[3], ids[3]], reason: 'één keer opnieuw geteld');
        klaar(fa, cast);
      });
    });

    test('alles herhalen: na het laatste het eerste', () {
      fakeAsync((fa) {
        final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, kef: kef);
        unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 2, alsZone: true, herhaal: 'all'));
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 22));
        expect(kef.geopend, ['${_ls50.id} ${ids[2]}', '${_ls50.id} ${ids[0]}']);
        expect(cast.rijVan(_ls50.id)!.index, 0);
        klaar(fa, cast);
      });
    });

    test('DE GRENS: zonder herhalen houdt hij op na het laatste', () {
      fakeAsync((fa) {
        final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, kef: kef);
        unawaited(cast.play(_ls50.id, [ids[0], ids[1], ids[2]], 2, alsZone: true));
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 25));
        expect(kef.geopend, ['${_ls50.id} ${ids[2]}']);
        expect(cast.rijVan(_ls50.id), isNull);
        klaar(fa, cast);
      });
    });

    test('wie via de pc meespeelt, begint mee opnieuw', () {
      fakeAsync((fa) {
        final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
        final cast = maak(fa, kef: kef);
        // De volger begint trager (1,3 s aanloop); de pc zet hem gelijk met de leider, en dan zijn ze samen aan het eind.
        kef.aanloopUs[_ls50b.id] = 1300000;
        unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true, herhaal: 'one'));
        fa.flushMicrotasks();
        unawaited(cast.groepeer(_ls50.id, [_ls50b.id]));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend, ['${_ls50.id} ${ids[0]}', '${_ls50b.id} ${ids[0]}']);
        fa.elapse(const Duration(seconds: 22));
        expect(kef.geopend.where((g) => g == '${_ls50.id} ${ids[0]}'), hasLength(2), reason: 'de leider herhaalt');
        expect(kef.geopend.where((g) => g == '${_ls50b.id} ${ids[0]}'), hasLength(2), reason: 'en de volger mee');
        expect(kef.geopend.where((g) => g.endsWith(ids[1])), isEmpty);
        // Staat de volger aan zijn eigen einde al stil, dan begint hij meteen mee opnieuw — niet nog eens 0,6 s wachten op
        // een einde dat al voorbij is, zoals bij een volger die nog speelt.
        List<int> op(String wie) =>
            [for (var i = 0; i < kef.geopend.length; i++) if (kef.geopend[i].startsWith(wie)) kef.geopendOp[i]];
        expect((op(_ls50b.id)[1] - op(_ls50.id)[1]) ~/ 1000, inInclusiveRange(0, 550),
            reason: 'de stilstaande volger meteen opnieuw, samen met de leider');
        klaar(fa, cast);
      });
    });
  });

  test('een Move die met de KEF meespeelt, krijgt hetzelfde nummer elke ronde opnieuw klaar', () {
    fakeAsync((fa) {
      final kef = _Kef(() => _t0 + fa.elapsed.inMicroseconds);
      final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, upnp: sonos, kef: kef);
      unawaited(cast.play(_ls50.id, [ids[0], ids[1]], 0, alsZone: true, herhaal: 'one'));
      fa.flushMicrotasks();
      unawaited(cast.groepeer(_ls50.id, [_move.id]));
      fa.elapse(const Duration(seconds: 2));
      expect(sonos.speelt, ids[0]);
      expect(sonos.klaar, ids[0]);
      for (final na in [24, 44]) {
        fa.elapse(Duration(seconds: na == 24 ? 22 : 20));
        expect(sonos.speelt, ids[0], reason: 'na $na s');
        expect(sonos.klaar, ids[0], reason: 'na $na s: weer klaargezet');
      }
      expect(sonos.geopend, 1, reason: 'hij ging telkens zelf opnieuw, naadloos');
      klaar(fa, cast);
    });
  });

  test('volgende gaat één verder, ook bij één nummer herhalen; aan het eind bij alles herhalen naar het eerste', () {
    fakeAsync((fa) {
      final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, upnp: sonos);
      unawaited(cast.play(_move.id, [ids[0], ids[1], ids[2]], 2, alsZone: true, herhaal: 'all'));
      fa.flushMicrotasks();
      unawaited(cast.control(_move.id, 'next'));
      fa.flushMicrotasks();
      expect(cast.rijVan(_move.id)!.index, 0);
      expect(sonos.speelt, ids[0]);
      unawaited(cast.zetHerhaal(_move.id, 'one'));
      fa.flushMicrotasks();
      unawaited(cast.control(_move.id, 'next'));
      fa.flushMicrotasks();
      expect(cast.rijVan(_move.id)!.index, 1, reason: 'zoals op een toestel: volgende is volgende');
      expect(sonos.speelt, ids[1]);
      unawaited(cast.control(_move.id, 'previous'));
      fa.flushMicrotasks();
      expect(cast.rijVan(_move.id)!.index, 0);
      klaar(fa, cast);
    });
  });

  test('herhalen blijft staan bij een nieuwe rij (zoals de knop op een toestel), tot iemand het omzet', () {
    fakeAsync((fa) {
      final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, upnp: sonos);
      unawaited(cast.zetHerhaal(_move.id, 'all'));
      fa.flushMicrotasks();
      expect(cast.herhaalVan(_move.id), 'all', reason: 'ook als hij nog niets speelt');
      unawaited(cast.play(_move.id, [ids[1], ids[2]], 0, alsZone: true));
      fa.flushMicrotasks();
      expect(cast.herhaalVan(_move.id), 'all');
      unawaited(cast.play(_move.id, [ids[0]], 0, alsZone: true, herhaal: 'off'));
      fa.flushMicrotasks();
      expect(cast.herhaalVan(_move.id), 'off', reason: 'een overdracht zegt het wel');
      expect(cast.herhaalVan(_ls50.id), 'off', reason: 'per speaker');
      klaar(fa, cast);
    });
  });

  test('tussendoor beluisteren herhaalt niet: een kopie speelt één keer, dan wacht hij op je keuze', () {
    fakeAsync((fa) {
      final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, upnp: sonos);
      unawaited(cast.play(_move.id, [ids[0], ids[1]], 0, alsZone: true, herhaal: 'one'));
      fa.flushMicrotasks();
      unawaited(cast.tussendoor(_move.id, a: ids[0], b: ids[2]));
      fa.flushMicrotasks();
      expect(sonos.speelt, ids[2]);
      expect(sonos.klaar, isNull, reason: 'niets klaar: na de kopie wacht hij');
      unawaited(cast.tussendoorKlaar(_move.id));
      fa.flushMicrotasks();
      expect(sonos.speelt, ids[0]);
      expect(sonos.klaar, ids[0], reason: 'terug in de rij herhaalt hij weer');
      klaar(fa, cast);
    });
  });

  test('een radio herhaalt niet: die gaat verder met wat de radio geeft', () {
    fakeAsync((fa) {
      final sonos = _Sonos(() => _t0 + fa.elapsed.inMicroseconds);
      final cast = maak(fa, upnp: sonos);
      unawaited(cast.zetHerhaal(_move.id, 'one'));
      unawaited(cast.play(_move.id, [ids[0], ids[1]], 0, alsZone: true, radio: 'Radio A'));
      fa.flushMicrotasks();
      expect(sonos.klaar, ids[1]);
      fa.elapse(const Duration(seconds: 26));
      expect(cast.rijVan(_move.id)!.index, 1);
      klaar(fa, cast);
    });
  });

  test('volgendeIndex en herhaalStand: zoals een toestel verdergaat', () {
    expect(volgendeIndex(0, 3), 1);
    expect(volgendeIndex(2, 3), isNull);
    expect(volgendeIndex(2, 3, herhaal: 'all'), 0);
    expect(volgendeIndex(1, 3, herhaal: 'one'), 1);
    expect(volgendeIndex(0, 1, herhaal: 'all'), 0);
    expect(volgendeIndex(2, 3, herhaal: 'all', radio: true), isNull, reason: 'een radio vult zelf aan');
    expect(volgendeIndex(1, 3, herhaal: 'one', radio: true), 2);
    expect(volgendeIndex(0, 0, herhaal: 'all'), isNull);
    expect([for (final s in ['one', 'all', 'off', '', 'iets', null]) herhaalStand(s)], ['one', 'all', 'off', 'off', 'off', 'off']);
  });

  test('de stand van een speaker zegt wat hij herhaalt — zo reist het mee naar het toestel dat overneemt', () {
    const s = (
      id: '192.168.0.100',
      naam: 'KEF',
      trackId: 'x',
      index: 0,
      lengte: 1,
      speelt: true,
      positieMs: 10000,
      duurMs: 200000,
      opMs: 1000,
      volume: 10,
      radio: '',
    );
    expect(speakerAlsStand(s, ['x'], nuMs: 1000, herhaal: 'all')['repeat'], 'all');
    expect(speakerAlsStand(s, ['x'], nuMs: 1000)['repeat'], 'off');
  });

  test('de pc geeft het door: de knop, de overdracht naar een speaker en van een speaker, de zonelijst', () {
    final srv = File('lib/lan/server.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(srv, contains("          case 'repeat':\n            await cast.zetHerhaal(speaker, '\${op['stand'] ?? 'off'}');\n"));
    expect("herhaal: '\${bron['repeat'] ?? 'off'}'".allMatches(srv), hasLength(2),
        reason: 'de overdracht naar een speaker, en een toestel dat samen met een Sonos gaat spelen');
    expect(srv, contains('geschud: cast.isGeschud(id), herhaal: cast.herhaalVan(id));'));
    expect(srv, contains('    zones.speakerGeschud = cast.isGeschud;\n    zones.speakerHerhaal = cast.herhaalVan;\n'));
    final cast = File('lib/lan/cast_manager.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(cast, contains('geschud: s.geschud, herhaal: herhaalVan(gekozen));'),
        reason: 'een andere leider in de groep neemt het herhalen mee');
  });
}
