// Wachten tot een nummer dat met een zin gehaald wordt er is (landing.dart), en wat daarna op proef mag staan.
import 'package:debridmusic/landing.dart';
import 'package:debridmusic/models.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Track _t(String titel, {int seconden = 218}) => Track(
    path: '/m/$titel.flac', title: titel, artist: 'Wes', album: '', duration: Duration(seconds: seconden));

void main() {
  test('één keer, zodra het er is', () {
    fakeAsync((klok) {
      final bij = ChangeNotifier();
      Track? er;
      final gedaan = <String>[];
      wachtOpLanding(bij: bij, kijk: () => er, dan: (t) => gedaan.add(t.title), nodig: () => true);
      bij.notifyListeners();
      expect(gedaan, isEmpty);
      er = _t('Alane');
      bij.notifyListeners();
      bij.notifyListeners();
      expect(gedaan, ['Alane']);
      expect(klok.pendingTimers, isEmpty);
    });
  });

  test('niet meer na Stop, en niet een half uur later', () {
    fakeAsync((klok) {
      final bij = ChangeNotifier();
      final gedaan = <String>[];
      var nodig = true;
      wachtOpLanding(bij: bij, kijk: () => _t('Alane'), dan: (t) => gedaan.add(t.title), nodig: () => nodig);
      nodig = false;
      bij.notifyListeners();
      nodig = true;
      bij.notifyListeners();
      wachtOpLanding(bij: bij, kijk: () => _t('Alane'), dan: (t) => gedaan.add(t.title), nodig: () => true);
      klok.elapse(kWachtOpLanding);
      bij.notifyListeners();
      expect(gedaan, isEmpty);
    });
  });

  test('op proef komt alleen wat echt nieuw is', () {
    bool nieuw(Track t, String? id, {int seconden = 218}) =>
        isNieuwGeland(t, id: id, ids: {'had'}, seconden: seconden, marge: 12);
    expect(nieuw(_t('Alane'), 'nieuw'), isTrue);
    expect(nieuw(_t('Alane'), 'had'), isFalse, reason: 'je eigen muziek nooit');
    expect(nieuw(_t('Alane'), null), isFalse);
    expect(nieuw(_t('Alane', seconden: 400), 'nieuw'), isFalse, reason: 'een andere versie die toevallig binnenkwam');
    expect(nieuw(_t('Alane', seconden: 0), 'nieuw'), isFalse, reason: 'lengte nog niet gelezen');
    expect(nieuw(_t('Alane', seconden: 400), 'nieuw', seconden: 0), isTrue);
  });
}
