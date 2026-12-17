// De audiofocus na een "nee" — 02-12-2026, Android Auto zonder geluid.
//
// Om 15:17:05 weigerde Android de focus één keer. Daarna vroeg de app hem twee uur lang niet meer
// echt aan, omdat audio_session 0.2.4 de geweigerde aanvraag bewaart en elke volgende aanvraag
// meteen met "ja" beantwoordt. In de auto liep het nummer door zonder geluid. Zie
// [vraagFocusMetHerkansing].

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/now_playing.dart';

/// Doet wat `AndroidAudioManager.kt` van audio_session 0.2.4 doet, de val inbegrepen:
///
///     fun requestAudioFocus(args: List<*>): Boolean {
///         if (audioFocusRequest != null) {
///             return true
///         }
///         ...
///         audioFocusRequest = builder.build()
///         val status = AudioManagerCompat.requestAudioFocus(audioManager!!, audioFocusRequest!!)
///         val success = status == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
///         ...
///         return success
///     }
///
/// `abandonAudioFocus` zet `audioFocusRequest` weer op null.
class NepSessie {
  NepSessie(this.android);

  /// Wat Android achtereenvolgens antwoordt op een échte aanvraag.
  final List<bool> android;
  Object? _aanvraag;

  /// Hoe vaak Android werkelijk gevraagd werd.
  int echteVragen = 0;
  int losgelaten = 0;

  /// Of Android ons de focus werkelijk gaf.
  bool heeftFocus = false;

  Future<bool> setActive(bool aan) async {
    if (aan) {
      if (_aanvraag != null) return true; // de val: "ja" zonder te vragen
      _aanvraag = Object();
      echteVragen++;
      heeftFocus = android.removeAt(0);
      return heeftFocus;
    }
    losgelaten++;
    _aanvraag = null;
    heeftFocus = false;
    return true;
  }
}

void main() {
  group('de val in audio_session', () {
    test('na één "nee" zegt de bibliotheek "ja" zonder Android te vragen', () async {
      // Zo bleef het op 02-12 twee uur stil in de auto: pauzeren en weer spelen hielp niet.
      final s = NepSessie([false, true]);
      expect(await s.setActive(true), isFalse);
      expect(await s.setActive(true), isTrue, reason: 'de bibliotheek zegt ja');
      expect(s.heeftFocus, isFalse, reason: 'maar Android gaf niets');
      expect(s.echteVragen, 1);
    });
  });

  group('na een "nee" opnieuw — en dan echt', () {
    test('DE KERN: "nee" en daarna "ja" geeft de focus werkelijk', () async {
      final s = NepSessie([false, true]);
      final wachten = <Duration>[];
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => true,
        wacht: (d) async => wachten.add(d),
      );
      expect(uitkomst, FocusUitkomst.gekregen);
      expect(s.heeftFocus, isTrue);
      expect(s.echteVragen, 2, reason: 'de tweede poging moet Android echt bereiken');
      expect(wachten, [const Duration(seconds: 1)]);
    });

    test('DE VAL: zonder loslaten is de tweede poging een leugen', () async {
      // Wat de reparatie voorkomt: dezelfde herkansing, maar zonder [laatLos].
      final s = NepSessie([false, true]);
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () async {},
        speelt: () => true,
        wacht: (_) async {},
      );
      expect(uitkomst, FocusUitkomst.gekregen);
      expect(s.heeftFocus, isFalse);
      expect(s.echteVragen, 1);
    });

    test('wie de focus meteen krijgt, laat niets los en schrijft niets op', () async {
      final s = NepSessie([true]);
      final log = <String>[];
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => true,
        log: log.add,
        wacht: (_) async => fail('niet wachten'),
      );
      expect(uitkomst, FocusUitkomst.gekregen);
      expect(s.losgelaten, 0);
      expect(s.heeftFocus, isTrue);
      expect(log, isEmpty);
    });

    test('blijft het "nee", dan na vier herkansingen ophouden', () async {
      final s = NepSessie([false, false, false, false, false]);
      final wachten = <Duration>[];
      final log = <String>[];
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => true,
        log: log.add,
        wacht: (d) async => wachten.add(d),
      );
      expect(uitkomst, FocusUitkomst.geweigerd);
      expect(s.echteVragen, 5);
      expect(s.losgelaten, 5, reason: 'ook na het laatste "nee": de volgende druk op spelen vraagt echt');
      expect(wachten, focusHerkansingen);
      expect(log.first, 'FOCUS GEWEIGERD bij afspelen (poging 1) — opnieuw over 1s');
      expect(log.last, 'FOCUS GEWEIGERD bij afspelen (poging 5)');
    });

    test('het logboek zegt bij welke poging het lukte', () async {
      final s = NepSessie([false, false, true]);
      final log = <String>[];
      await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => true,
        log: log.add,
        wacht: (_) async {},
      );
      expect(log, [
        'FOCUS GEWEIGERD bij afspelen (poging 1) — opnieuw over 1s',
        'FOCUS GEWEIGERD bij afspelen (poging 2) — opnieuw over 3s',
        'FOCUS bij poging 3: gekregen',
      ]);
    });

    test('wie intussen pauzeert, krijgt geen nieuwe poging', () async {
      final s = NepSessie([false, true]);
      var speelt = true;
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => speelt,
        wacht: (_) async => speelt = false,
      );
      expect(uitkomst, FocusUitkomst.gestopt);
      expect(s.echteVragen, 1);
      expect(s.losgelaten, 1);
    });

    test('stond hij al stil bij het "nee", dan niet eens wachten', () async {
      final s = NepSessie([false, true]);
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => false,
        wacht: (_) async => fail('niet wachten'),
      );
      expect(uitkomst, FocusUitkomst.gestopt);
    });

    test('na hervatten uit zichzelf: één vraag, wel loslaten, geen herkansing', () async {
      final s = NepSessie([false, true]);
      final log = <String>[];
      final uitkomst = await vraagFocusMetHerkansing(
        vraag: () => s.setActive(true),
        laatLos: () => s.setActive(false),
        speelt: () => true,
        opnieuw: false,
        erbij: ' na hervatten',
        log: log.add,
        wacht: (_) async => fail('niet wachten'),
      );
      expect(uitkomst, FocusUitkomst.geweigerd);
      expect(log, ['FOCUS GEWEIGERD bij afspelen na hervatten (poging 1)']);
      // En wie daarna zelf op spelen drukt, bereikt Android echt.
      expect(await s.setActive(true), isTrue);
      expect(s.echteVragen, 2);
      expect(s.heeftFocus, isTrue);
    });
  });

  group('aangesloten in de app', () {
    final bron = File('lib/now_playing.dart').readAsStringSync();
    final claim = bron.substring(bron.indexOf('Future<void> _claimAudioFocus('));

    test('de speler vraagt via de herkansing, en laat los met setActive(false)', () {
      expect(claim, contains('vraagFocusMetHerkansing('));
      expect(claim, contains('vraag: () => session.setActive(true)'));
      expect(claim, contains('laatLos: () => session.setActive(false)'));
      expect(claim, contains('opnieuw: !uitWacht'));
      // Het logboek moet blijven zeggen of het een hervatting uit zichzelf was: dat scheidt
      // "de app hervatte en mocht niet" van "jij drukte op spelen en kreeg nee".
      expect(claim, contains("erbij: uitWacht ? ' na hervatten' : '',"));
    });

    test('één aanvraag tegelijk, en een fout breekt de ketting niet', () {
      expect(claim, contains('focusKetting = focusKetting.then('));
      expect(claim, contains('if (ronde != focusRonde) return;'));
      expect(claim, contains('speelt: () => player.playing && ronde == focusRonde'));
      expect(claim, contains("_audioLog?.line('FOCUS-AANVRAAG FAALDE: \$e')"));
    });

    test('nergens anders een kale setActive(true) die de val weer opent', () {
      final code = bron.split('\n').where((r) => !r.trimLeft().startsWith('//')).join('\n');
      expect(RegExp(r'setActive\(true\)').allMatches(code).length, 1);
    });

    // 17-12-2026: het inspreken vroeg de focus eerst met een kale setActive(true) terug. Eén "nee" van Android, en de
    // auto was weer stil.
    test('na het inspreken langs dezelfde weg, met herkansing', () {
      expect(
          bron,
          contains('      if (inspraakLuistert.value || !focusNaInspraak) return;\n'
              '      focusNaInspraak = false;\n'
              '      if (player.playing) unawaited(vraagFocus());\n'));
    });
  });
}
