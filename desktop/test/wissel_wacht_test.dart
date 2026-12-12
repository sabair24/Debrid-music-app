/// Bij een gewone wissel in een groep wacht de volger op de leider.
///
/// Saber, 28-11-2026, de Shield in een groep met de KEF LS50: bij bijna elke wissel sprong de Shield 0,2–0,35 s terug
/// (+251, +358, +215, +309, +274 ms gemeten) — *"ja dat stoort"*. Een KEF heeft geen klaargezet volgend nummer: de pc
/// start het pas als het vorige afgelopen is, en de KEF begint later dan de Shield, die zelf meteen doorging. Nu begint
/// de Shield het volgende nummer gepauzeerd en wacht hij zo lang als hij geleerd heeft (of tot het anker er is).
library;

import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/samen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

class _Speler implements VolgSpeler {
  _Speler(this.t);
  Track t;
  Duration plek = Duration.zero;
  final seeks = <Duration>[];
  @override
  bool playing = true;
  @override
  Track? get current => t;
  @override
  Duration get positieNauwkeurig => plek;
  @override
  List<Track> get queueTracks => [t];
  @override
  void pauzeer() => playing = false;
  @override
  void seek(Duration d) => seeks.add(d);
  @override
  void speelAf() => playing = true;
  @override
  Future<void> zetSnelheid(double v) async {}
  @override
  Future<void> neemOver(List<Track> r, int i, Duration positie,
      {bool spelen = true, bool shuffle = false, RepeatMode herhaal = RepeatMode.off}) async {}
  @override
  bool zetRijRondHuidig(List<Track> r, int i) => true;
}

Track _nr(String id) => Track(path: '/m/$id.flac', title: id, artist: 'A', album: 'B');

void main() {
  late _Speler s;
  late SamenVolger v;
  late List<String> log;

  SamenVolger volger(FakeAsync fa) => SamenVolger(
      speler: s,
      nummer: _nr,
      idVan: (x) => x.title,
      klok: KlokIjk(),
      vertragingMs: () => 0,
      nuMs: () => 1000000 + fa.elapsed.inMilliseconds,
      log: log.add);

  /// Een anker van de KEF voor nummer [id] op [positieMs], gemeten met [onzeker] ms onzekerheid.
  SamenAnker anker(String id, int positieMs, {int onzeker = 5}) => SamenAnker(
      groep: 'spk:kef',
      trackId: id,
      rij: [id],
      index: 0,
      positieMs: positieMs,
      pcMs: KlokIjk().nuPcMs(),
      speelt: true,
      onzekerMs: onzeker);

  /// Een gewone wissel naar [id]: de speler vraagt de wachttijd en begint het nummer; de leider begint [later] ms later.
  void wissel(FakeAsync fa, String id, int later, {bool gewoon = true}) {
    // Zoals in de app: het nieuwe nummer staat er al als de speler naar de wachttijd vraagt.
    s
      ..t = _nr(id)
      ..plek = Duration(milliseconds: 300 + later);
    if (gewoon) v.wisselWacht();
    v.opAnker(anker(id, 300));
    fa.elapse(const Duration(milliseconds: 600));
  }

  setUp(() {
    s = _Speler(_nr('a'));
    log = [];
  });

  test('zonder groep geen wachten', () {
    fakeAsync((fa) {
      v = volger(fa);
      expect(v.wisselWacht(), Duration.zero);
    });
  });

  test('staat de leider stil, dan geen wachten (ook als er al iets geleerd is)', () {
    fakeAsync((fa) {
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      wissel(fa, 'b', 250);
      expect(v.wisselWachtVoor('spk:kef'), greaterThan(0));
      v.opAnker(SamenAnker(
          groep: 'spk:kef', trackId: 'b', rij: const ['b'], index: 0, positieMs: 5000, pcMs: KlokIjk().nuPcMs(), speelt: false));
      expect(v.wisselWacht(), Duration.zero);
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('alleen een meting van het nummer waarvoor hij wachtte, telt (niet van een nummer waar je daarna heen ging)', () {
    fakeAsync((fa) {
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      s.t = _nr('c');
      v.wisselWacht();
      // Meteen terug naar b (zelf gekozen): de leider speelt b, deze speler ook, 250 ms verschil.
      s
        ..t = _nr('b')
        ..plek = const Duration(milliseconds: 550);
      v.opAnker(anker('b', 300));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), 0);
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('DE KERN: de KEF begint 250 ms later — de volger leert te wachten, en na een paar wissels klopt het', () {
    fakeAsync((fa) {
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWacht(), Duration.zero, reason: 'de eerste keer weet hij het nog niet');
      wissel(fa, 'b', 250);
      // 0,8 × 250, op een ms na: de klok van de volger loopt ook in fakeAsync echt door (CI 12-12-2026: 199).
      final eerst = v.wisselWachtVoor('spk:kef');
      expect(eerst, closeTo(200, 2), reason: '0,8 × 250');
      expect(log.last, contains('wachten bij een wissel $eerst ms'));
      // Volgende wissel: hij wacht wat hij leerde (~200 ms), de KEF was nog 50 ms later.
      expect(v.wisselWacht(), Duration(milliseconds: eerst));
      wissel(fa, 'c', 50);
      // 200 + 0,8 × 50 (op een ms na: de klok van de toets loopt een fractie mee).
      final na = v.wisselWachtVoor('spk:kef');
      expect(na, closeTo(240, 2));
      // Een nummer dat je zelf koos (geen gewone wissel), 10 ms te vroeg: daar leert hij niets van.
      wissel(fa, 'd', 10, gewoon: false);
      expect(v.wisselWachtVoor('spk:kef'), na, reason: 'zonder gewone wissel (zelf gekozen) leert hij niets');
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('een naadloze leider (Sonos): de volger is niet te vroeg, en het wachten blijft 0', () {
    fakeAsync((fa) {
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      wissel(fa, 'b', -30);
      expect(v.wisselWachtVoor('spk:kef'), 0, reason: 'te laat is geen reden om te wachten');
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('een onzekere meting leert niets; de eerste precieze wel, en na 15 s geen enkele meer', () {
    fakeAsync((fa) {
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      s
        ..t = _nr('b')
        ..plek = const Duration(milliseconds: 550);
      v.wisselWacht();
      v.opAnker(anker('b', 300, onzeker: 70));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), 0, reason: 'een grove meting na de wissel');
      v.opAnker(anker('b', 300));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), greaterThan(150));
      // Te laat: een wissel waarvan pas na 15 s een precieze meting kwam.
      final voor = v.wisselWachtVoor('spk:kef');
      s
        ..t = _nr('c')
        ..plek = const Duration(milliseconds: 800);
      v.wisselWacht();
      fa.elapse(const Duration(seconds: 16));
      v.opAnker(anker('c', 300));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), voor);
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('een sprong op een grove meting vlak na de wissel telt mee in wat hij leert (Trick Me, 28-11-2026)', () {
    // Live: "In begin van de liedjes verspringt het". Grof +278 ms → gesprongen; de eerste precieze meting zag daarna
    // nog +17, en alleen dat leerde hij (66 → 80 ms). De wissel was +295: dat moet hij leren.
    fakeAsync((fa) {
      // Al op de plek van de leider bij a: geen sprong daar (dan gold de rust van 4 s erna).
      s.plek = const Duration(milliseconds: 60000);
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      expect(s.seeks, isEmpty);
      s
        ..t = _nr('b')
        ..plek = const Duration(milliseconds: 300 + 278);
      v.wisselWacht();
      v.opAnker(anker('b', 300, onzeker: 70));
      fa.elapse(const Duration(milliseconds: 600));
      expect(s.seeks, hasLength(1), reason: 'in het begin mag een grove meting springen');
      expect(v.wisselWachtVoor('spk:kef'), 0, reason: 'een grove meting leert niets');
      // Na de sprong (de speler springt hier niet zelf): nog 17 ms te vroeg, nu precies gemeten.
      s.plek = const Duration(milliseconds: 300 + 17);
      v.opAnker(anker('b', 300));
      fa.elapse(const Duration(milliseconds: 600));
      // 0,8 × (17 + 278 − de spoelmarge van 20) = 220.
      expect(v.wisselWachtVoor('spk:kef'), closeTo(220, 4));
      // 278 − 20 = 258, op een milliseconde na: de klok van de volger loopt ook binnen fakeAsync echt door (CI 30-11-2026:
      // "waarvan 257 gesprongen", lokaal onder last net zo).
      final regel = log.where((r) => r.contains('wachten bij een wissel')).last;
      final gesprongen = RegExp(r'waarvan (\d+) gesprongen').firstMatch(regel);
      expect(gesprongen, isNotNull, reason: regel);
      expect(int.parse(gesprongen!.group(1)!), closeTo(258, 3));
      // De volgende wissel begint weer bij nul: zonder sprong leert hij alleen wat hij dan meet.
      s
        ..t = _nr('c')
        ..plek = const Duration(milliseconds: 300 + 10);
      v.wisselWacht();
      v.opAnker(anker('c', 300));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), closeTo(228, 4), reason: '220 + 0,8 × 10, niet nog eens de sprong van b');
      expect(log.where((r) => r.contains('wachten bij een wissel')).last, isNot(contains('gesprongen')));
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('twee sprongen na één wissel (grof, en na de rust nog eens): allebei tellen mee', () {
    fakeAsync((fa) {
      // Al op de plek van de leider bij a: geen sprong daar.
      s.plek = const Duration(milliseconds: 60000);
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      s
        ..t = _nr('b')
        ..plek = const Duration(milliseconds: 300 + 500);
      v.wisselWacht();
      v.opAnker(anker('b', 300, onzeker: 70));
      fa.elapse(const Duration(milliseconds: 600));
      expect(s.seeks, hasLength(1));
      // De sprong landde nog 200 ms te vroeg (grof gemeten); na de rust van 4 s springt hij nog eens.
      s.plek = const Duration(milliseconds: 300 + 200);
      fa.elapse(const Duration(milliseconds: 4500));
      expect(s.seeks, hasLength(2));
      s.plek = const Duration(milliseconds: 300 + 10);
      v.opAnker(anker('b', 300));
      fa.elapse(const Duration(milliseconds: 600));
      // 0,8 × (10 + (500 − 20) + (200 − 20)) = 536.
      expect(v.wisselWachtVoor('spk:kef'), closeTo(536, 4));
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('een sprong buiten een gewone wissel telt niet mee bij de volgende', () {
    fakeAsync((fa) {
      // Al op de plek van de leider bij a: geen sprong daar (dan gold de rust van 4 s erna).
      s.plek = const Duration(milliseconds: 60000);
      v = volger(fa)..opAnker(anker('a', 60000));
      fa.elapse(const Duration(milliseconds: 600));
      expect(s.seeks, isEmpty);
      // Zelf naar b gegaan (geen gewone wissel): de volger springt, maar leert niets.
      s
        ..t = _nr('b')
        ..plek = const Duration(milliseconds: 300 + 400);
      v.opAnker(anker('b', 300, onzeker: 70));
      fa.elapse(const Duration(milliseconds: 600));
      expect(s.seeks, hasLength(1));
      // Daarna een gewone wissel naar c, 30 ms te vroeg: alleen die 30 telt.
      s
        ..t = _nr('c')
        ..plek = const Duration(milliseconds: 300 + 30);
      v.wisselWacht();
      v.opAnker(anker('c', 300));
      fa.elapse(const Duration(milliseconds: 600));
      expect(v.wisselWachtVoor('spk:kef'), closeTo(24, 2));
      v.stop(pauzeer: false);
      fa.flushTimers(flushPeriodicTimers: false);
    });
  });

  test('de speler: na een gewone wissel gepauzeerd openen en na de wachttijd spelen; een tik begint meteen', () {
    final p = _bron('lib/player.dart');
    final einde = p.indexOf('      case NaHetEinde.volgende:');
    final rest = p.substring(einde, p.indexOf('\n  }\n', einde));
    expect(rest, contains('        if (!radioMode) _natuurlijkeWissel = true;\n        next();'));
    final open = p.indexOf('  Future<void> _openCurrent({bool spelen = true, Duration vanaf = Duration.zero}) async {');
    final lijf = p.substring(open, p.indexOf('\n  }\n', open));
    expect(lijf, contains('final wacht = _natuurlijkeWissel ? (wisselWacht?.call() ?? Duration.zero) : Duration.zero;'));
    expect(lijf, contains('    _natuurlijkeWissel = false;'));
    expect(lijf, contains('await _player.open(Media(bron, start: start), play: spelen && wacht <= Duration.zero);'));
    expect(lijf, contains('if (gen == _wisselGen && current?.path == t.path && !playing) unawaited(_player.play());'));
    final volgende = p.indexOf('  Future<void> next() async {');
    expect(p.substring(volgende, p.indexOf('\n  }\n', volgende)), contains('    _natuurlijkeWissel = false;'),
        reason: 'aan het eind van de rij blijft de vlag niet hangen tot een tik');
    expect(_bron('lib/main.dart'), contains('  player.wisselWacht = samenVolger.wisselWacht;'));
  });
}
