// Voorrang in de wachtrijen van de bronnen (voorrang.dart; Saber, 21-12-2026: "dat laden van artiesten duurt toch altijd heel
// lang"). Op de pc stond een vraag van de artiestpagina 8 tot 15 s achter het achtergrondwerk (warm.log, 21-12-2026).

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DE KERN: wie met voorrang vraagt, gaat vóór alles wat al zonder voorrang wachtte', () async {
    final rij = Wachtrij();
    const poos = Duration(milliseconds: 30);
    final volgorde = <String>[];
    final achter = [
      for (var i = 0; i < 6; i++) rij.beurt(poos).then((_) => volgorde.add('achter$i')),
    ];
    // Even later, als de achtergrond al in de rij staat.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final voor = metVoorrang(() => rij.beurt(poos).then((_) => volgorde.add('pagina')));
    await Future.wait([...achter, voor]);
    expect(volgorde.indexOf('pagina'), lessThanOrEqualTo(2),
        reason: 'de pagina kreeg pas beurt ${volgorde.indexOf('pagina')}: $volgorde');
  });

  test('onderling blijft de volgorde, met en zonder voorrang', () async {
    final rij = Wachtrij();
    const poos = Duration(milliseconds: 5);
    final volgorde = <int>[];
    await Future.wait([for (var i = 0; i < 5; i++) rij.beurt(poos).then((_) => volgorde.add(i))]);
    expect(volgorde, [0, 1, 2, 3, 4]);
    volgorde.clear();
    await metVoorrang(() => Future.wait([for (var i = 0; i < 5; i++) rij.beurt(poos).then((_) => volgorde.add(i))]));
    expect(volgorde, [0, 1, 2, 3, 4]);
  });

  test('de voorrang reist mee door await en latere vragen', () async {
    expect(heeftVoorrang, isFalse);
    await metVoorrang(() async {
      expect(heeftVoorrang, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(heeftVoorrang, isTrue);
      await Future<void>(() => expect(heeftVoorrang, isTrue));
    });
    expect(heeftVoorrang, isFalse);
    zonderVoorrang(() => expect(heeftVoorrang, isFalse));
    await metVoorrang(() async => zonderVoorrang(() => expect(heeftVoorrang, isFalse)));
  });

  test('de beurten houden de afstand, ook met voorrang', () async {
    final rij = Wachtrij();
    const poos = Duration(milliseconds: 40);
    final t = <int>[];
    final klok = Stopwatch()..start();
    await Future.wait([
      for (var i = 0; i < 3; i++) rij.beurt(poos).then((_) => t.add(klok.elapsedMilliseconds)),
      for (var i = 0; i < 3; i++) metVoorrang(() => rij.beurt(poos).then((_) => t.add(klok.elapsedMilliseconds))),
    ]);
    t.sort();
    for (var i = 1; i < t.length; i++) {
      expect(t[i] - t[i - 1], greaterThanOrEqualTo(poos.inMilliseconds - 5), reason: '$t');
    }
  });

  test('een klok die te vroeg afgaat houdt toch de afstand', () async {
    final rij = Wachtrij(wacht: (d) {
      final korter = d - const Duration(milliseconds: 5);
      return Future<void>.delayed(korter.isNegative ? Duration.zero : korter);
    });
    const poos = Duration(milliseconds: 40);
    // Met de klok waarop de rij zijn afstand houdt ([clock], de wandklok). Een stopwatch loopt op een andere klok en kwam
    // onder last 0,16 ms tekort (21-12-2026), terwijl de rij deed wat hij belooft.
    final begin = clock.now();
    await Future.wait([for (var i = 0; i < 3; i++) rij.beurt(poos)]);
    expect(clock.now().difference(begin), greaterThanOrEqualTo(poos * 2));
  });

  test('op neptijd, zoals in een schermtoets: de rij leest de tijd van dezelfde klok als zijn klokken', () {
    // Met `DateTime.now()` liep de tijd daar niet mee: de rij wachtte keer op keer opnieuw, en na de toets stond er nog
    // een klok (nu_speelt_foto_groter_test, 21-12-2026).
    fakeAsync((f) {
      final rij = Wachtrij();
      var klaar = 0;
      for (var i = 0; i < 3; i++) {
        unawaited(rij.beurt(const Duration(milliseconds: 40)).then((_) => klaar++));
      }
      f.elapse(const Duration(milliseconds: 79));
      expect(klaar, 2, reason: 'de afstand blijft ook op neptijd');
      f.elapse(const Duration(milliseconds: 1));
      expect(klaar, 3);
      expect(f.pendingTimers, isEmpty);
    });
  });

  test('een klok die terugspringt wacht niet een uur', () async {
    final rij = Wachtrij();
    await rij.beurt(const Duration(milliseconds: 10));
    rij.zetLaatsteVoorToets(DateTime.now().add(const Duration(hours: 1)));
    await rij.beurt(const Duration(milliseconds: 50)).timeout(const Duration(seconds: 1));
  });

  test('een fout bij wie zijn beurt kreeg, houdt de rij niet tegen', () async {
    final rij = Wachtrij();
    await rij.beurt(const Duration(milliseconds: 5)).then<void>((_) => throw StateError('boem')).catchError((_) {});
    await rij.beurt(const Duration(milliseconds: 5)).timeout(const Duration(seconds: 1));
    expect(rij.wachtend, 0);
  });

  test('verhoog: een vraag die al achteraan wachtte, gaat alsnog voor', () async {
    final rij = Wachtrij();
    const poos = Duration(milliseconds: 25);
    final volgorde = <String>[];
    final alles = [
      for (var i = 0; i < 5; i++) rij.beurt(poos, sleutel: 'a$i').then((_) => volgorde.add('a$i')),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(rij.verhoog('a4'), isTrue);
    expect(rij.verhoog('bestaat niet'), isFalse);
    await Future.wait(alles);
    expect(volgorde.indexOf('a4'), lessThanOrEqualTo(2), reason: '$volgorde');
  });

  test('de tussenpoos mag pas beslissen als de vraag vooraan staat, en weet of hij voorrang heeft', () async {
    final rij = Wachtrij();
    final gezien = <bool>[];
    await rij.beurtMet((v) {
      gezien.add(v);
      return Duration.zero;
    });
    await metVoorrang(() => rij.beurtMet((v) {
          gezien.add(v);
          return Duration.zero;
        }));
    expect(gezien, [false, true]);
  });

  test('vergeet: daarna is er geen vorige vraag om afstand van te houden', () async {
    final rij = Wachtrij();
    const poos = Duration(milliseconds: 300);
    await rij.beurt(poos);
    rij.vergeet();
    final klok = Stopwatch()..start();
    await rij.beurt(poos);
    expect(klok.elapsedMilliseconds, lessThan(poos.inMilliseconds));
  });

  test('Discogs: in een stoot voor een scherm zolang er budget is, de achtergrond laat ruimte over', () {
    Duration a(int over, bool v) => DiscogsService.afstandVoor(over: over, voorrang: v);
    expect(a(60, true), lessThan(const Duration(milliseconds: 300)));
    expect(a(15, true), lessThan(const Duration(milliseconds: 300)));
    expect(a(14, true), const Duration(milliseconds: 1100), reason: 'weinig over: de oude afstand');
    expect(a(4, true), const Duration(milliseconds: 3300));
    expect(a(60, false), const Duration(milliseconds: 1100), reason: 'de achtergrond nooit in een stoot');
    expect(a(29, false), const Duration(milliseconds: 3300), reason: 'onder de dertig: ruimte voor een pagina');
  });
}
