import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart' show RepeatMode, kAlleenHierZin;
import 'package:debridmusic/widget_stand.dart';
import 'package:flutter_test/flutter_test.dart';

/// Muziekwidgets op het startscherm van de gsm (Saber, 28-12-2026): wat de widget te zien krijgt, en wanneer dat
/// opnieuw naar het toestel moet.
Track nr(String titel, {String artiest = 'The Weeknd', String album = 'Starboy', int added = 0}) =>
    Track(path: '/m/$artiest/$album/$titel.flac', title: titel, artist: artiest, album: album, addedMs: added);

Album plaat(String titel, {String artiest = 'A', int added = 0, int nummers = 2}) => Album(
    titel,
    artiest,
    [for (var i = 0; i < nummers; i++) nr('$titel $i', artiest: artiest, album: titel, added: added)]);

WidgetStand stand({
  String titel = 'False Alarm',
  bool speelt = true,
  int positieMs = 10000,
  int op = 1000000,
  int? volume,
  bool? hart,
  String? waar,
  String? schijf,
  List<StraksRegel> straks = const [],
}) =>
    WidgetStand(
      sleutel: 'abc',
      titel: titel,
      artiest: 'The Weeknd',
      album: 'Starboy',
      speelt: speelt,
      positieMs: positieMs,
      duurMs: 220000,
      op: op,
      volume: volume,
      hart: hart,
      waar: waar,
      schijf: schijf,
      straks: straks,
    );

void main() {
  test('een fout van de speler, zo kort dat hij op elke widget past', () {
    const zinnen = {
      'Kan dit nummer niet openen — tcp: Network is unreachable': 'Nummer opent niet',
      'Er komt geen geluid — staat de pc aan?': 'Er komt geen geluid',
      'Je pc is niet te bereiken': 'Pc niet bereikbaar',
      'Geen verbinding met je pc — ik blijf het proberen': 'Pc niet bereikbaar',
      'Wacht op de download — de uploader hapert…': 'Wacht op de download',
      kAlleenHierZin: 'Niet op dit toestel',
      'Woonkamer is niet bereikbaar': 'Woonkamer is niet bereikbaar',
    };
    zinnen.forEach((lang, kort) => expect(korteFout(lang), kort));
    expect(korteFout(null), isNull);
  });

  group('wanneer de widget opnieuw getekend wordt', () {
    test('niets ervoor: altijd', () => expect(standVeranderd(null, stand()), isTrue));

    test('de tijd die gewoon doorloopt is geen wijziging', () {
      expect(standVeranderd(stand(), stand(positieMs: 40000, op: 1030000)), isFalse);
    });

    test('spoelen wel', () {
      expect(standVeranderd(stand(), stand(positieMs: 90000, op: 1001000)), isTrue);
      expect(standVeranderd(stand(positieMs: 90000), stand(positieMs: 2000, op: 1001000)), isTrue);
    });

    test('op pauze staat de tijd stil: dezelfde plek later is geen wijziging, een andere wel', () {
      final p = stand(speelt: false);
      expect(standVeranderd(p, stand(speelt: false, op: 1600000)), isFalse);
      expect(standVeranderd(p, stand(speelt: false, op: 1600000, positieMs: 60000)), isTrue);
    });

    test('pauze, titel, volume, hartje, speaker, cd-scan en wat straks komt', () {
      final s = stand();
      expect(standVeranderd(s, stand(speelt: false)), isTrue);
      expect(standVeranderd(s, stand(titel: 'Reminder')), isTrue);
      expect(standVeranderd(s, stand(volume: 40)), isTrue);
      expect(standVeranderd(s, stand(hart: true)), isTrue);
      expect(standVeranderd(s, stand(waar: 'Woonkamer')), isTrue);
      expect(standVeranderd(s, stand(schijf: 'abc_schijf')), isTrue);
      expect(standVeranderd(s, stand(straks: const [StraksRegel(plek: 3, titel: 'Reminder', artiest: 'x')])), isTrue);
    });
  });

  group('wat er straks komt', () {
    final rij = [for (var i = 0; i < 6; i++) nr('n$i')];

    test('de drie na het spelende, met hun plek in de wachtrij', () {
      final s = straksUit(rij, 1);
      expect([for (final r in s) r.titel], ['n2', 'n3', 'n4']);
      expect([for (final r in s) r.plek], [2, 3, 4]);
    });

    test('aan het eind wat er nog is, en niets zonder plek', () {
      expect([for (final r in straksUit(rij, 4)) r.titel], ['n5']);
      expect(straksUit(rij, 5), isEmpty);
      expect(straksUit(rij, -1), isEmpty);
      expect(straksUit(const [], 0), isEmpty);
    });
  });

  group('de laatste platen', () {
    test('laatst gehoord eerst, aangevuld met laatst toegevoegd, elke plaat één keer', () {
      final a = plaat('Oud', added: 1), b = plaat('Nieuw', added: 9), c = plaat('Gehoord', added: 2);
      final d = plaat('Eerder gehoord', added: 3), e = plaat('Midden', added: 5);
      final gehoord = {c.tracks[0].path: 500, c.tracks[1].path: 100, d.tracks[1].path: 300};
      final uit = laatstePlaten([a, b, c, d, e], (t) => gehoord[t.path]);
      expect([for (final x in uit) x.title], ['Gehoord', 'Eerder gehoord', 'Nieuw', 'Midden']);
    });

    test('losse nummers en lege platen niet', () {
      final los = Album('Los', 'A', [nr('Los')], isSingle: true);
      final leeg = Album('Leeg', 'A', []);
      expect([for (final x in laatstePlaten([los, leeg, plaat('Echt')], (_) => null)) x.title], ['Echt']);
    });

    test('dezelfde plaat is terug te vinden aan haar sleutel, een andere niet', () {
      expect(plaatSleutel(plaat('Dangerous', artiest: 'Michael Jackson')),
          plaatSleutel(plaat('Dangerous', artiest: 'Michael Jackson', nummers: 5)));
      expect(plaatSleutel(plaat('Dangerous', artiest: 'Michael Jackson')),
          isNot(plaatSleutel(plaat('Dangerous', artiest: 'Busta Rhymes'))));
    });
  });

  group('een tik op het volume', () {
    test('zachter mag meteen, harder hoogstens 20 per tik', () {
      expect(volumeNaTik(80, 2), 20);
      expect(volumeNaTik(30, 4), 40);
      expect(volumeNaTik(30, 10), 50);
      expect(volumeNaTik(0, 10), 20);
      expect(volumeNaTik(95, 10), 100);
    });

    test('nog eens op het eerste vakje terwijl het al zo staat, zet het stil', () {
      expect(volumeNaTik(10, 1), 0);
      expect(volumeNaTik(0, 1), 10);
    });
  });

  test('de stand gaat zonder pad of adres over het kanaal', () {
    final m = WidgetStand(
      sleutel: 'k',
      titel: 'T',
      artiest: 'A',
      album: 'B',
      speelt: true,
      positieMs: 5,
      duurMs: 6,
      op: 7,
      shuffle: true,
      herhaal: RepeatMode.one,
      volume: 40,
      hart: true,
      waar: 'Woonkamer',
      radio: true,
      vinyl: true,
      hoes: 'k_hoes',
      straks: const [StraksRegel(plek: 9, titel: 'N', artiest: 'M', hoes: 'x')],
      platen: const [WidgetPlaat(sleutel: 'p', titel: 'Plaat', hoes: 'h')],
    ).toMap();
    expect(m['herhaal'], 'one');
    expect(m['straks'], [
      {'plek': 9, 'titel': 'N', 'artiest': 'M', 'hoes': 'x'}
    ]);
    expect(m['platen'], [
      {'sleutel': 'p', 'titel': 'Plaat', 'hoes': 'h'}
    ]);
    expect([m['volume'], m['hart'], m['waar'], m['radio'], m['vinyl'], m['shuffle']],
        [40, true, 'Woonkamer', true, true, true]);
    expect(nummerSleutel(nr('False Alarm')), matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(nummerSleutel(nr('False Alarm')), isNot(nummerSleutel(nr('Reminder'))));
  });
}
