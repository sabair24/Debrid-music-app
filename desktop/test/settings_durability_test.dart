/// The one file with the passwords in it.
///
/// `settings.json` holds the Soulseek and RuTracker logins, the TorBox key and the TIDAL tokens,
/// and they exist nowhere else. It used to be written with a bare `writeAsString` — no temp file,
/// no rename — while every other state file in the app does it properly. And reading it swallowed
/// every error, so a truncated file came back as "every field is empty" and the next save made that
/// permanent.
///
/// Same shape of bug as the one that emptied `corrections.json`, on a file that is worse to lose.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';

void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('dm_settings_');
    setAppDirForTest(scratch.path);
  });

  tearDown(() {
    try {
      scratch.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<AppSettings> seeded() async {
    final s = AppSettings()
      ..soulseekUser = 'saber'
      ..soulseekPass = 'geheim'
      ..rutrackerUser = 'saber'
      ..rutrackerPass = 'ookgeheim'
      ..rutrackerCookie = 'bb_session=abc123'
      ..torboxToken = 'tb-key'
      ..musicRoot = r'D:\Flac music 2024';
    await s.save();
    return s;
  }

  group('an ordinary life', () {
    test('what you type comes back', () async {
      await seeded();
      final again = AppSettings();
      await again.load();

      expect(again.soulseekUser, 'saber');
      expect(again.soulseekPass, 'geheim');
      expect(again.rutrackerCookie, 'bb_session=abc123');
      expect(again.musicRoot, r'D:\Flac music 2024');
    });

    // Saber, 01-01-2027: boekjes scherper maken, met een schakelaar.
    test('boekjes scherper staat aan, en uit blijft uit', () async {
      final s = await seeded();
      expect(s.boekjeScherp, isTrue);
      s.boekjeScherp = false;
      await s.save();
      final again = AppSettings();
      await again.load();
      expect(again.boekjeScherp, isFalse);
    });

    test('a first run is not a failure', () async {
      final s = AppSettings();
      await s.load();
      expect(s.loadFailed, isFalse, reason: 'geen bestand is nieuw, niet stuk');
      expect(s.soulseekUser, isEmpty);
      // And saving works, because there is nothing to lose.
      s.soulseekUser = 'saber';
      await s.save();
      expect(AppSettings.file().existsSync(), isTrue);
    });

    test('the write leaves no temp file behind', () async {
      await seeded();
      final leftovers =
          scratch.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp')).toList();
      expect(leftovers, isEmpty);
    });
  });

  group('a file that got cut in half', () {
    test('is recovered from the spare, and nothing is lost', () async {
      await seeded();
      // The spare is written on every successful load, so read once to make one.
      await AppSettings().load();
      expect(AppSettings.backupFile().existsSync(), isTrue);

      final whole = AppSettings.file().readAsStringSync();
      AppSettings.file().writeAsStringSync(whole.substring(0, whole.length ~/ 2));

      final after = AppSettings();
      await after.load();

      expect(after.soulseekPass, 'geheim', reason: 'dit bestaat nergens anders');
      expect(after.rutrackerPass, 'ookgeheim');
      expect(after.loadFailed, isFalse, reason: 'hersteld, dus bewaren mag weer');
    });

    test('with no spare, it refuses to write blanks over your passwords', () async {
      await seeded();
      // De reservekopie met opzet weghalen. Sinds [AppSettings.save] hem meteen meeschrijft is
      // "geen spare" geen toestand die vanzelf ontstaat — en dat is precies de winst. Wat deze
      // toets vasthoudt is wat er dan nog moet gelden: een machine waar nooit iets gelukt is.
      if (AppSettings.backupFile().existsSync()) AppSettings.backupFile().deleteSync();
      final whole = AppSettings.file().readAsStringSync();
      AppSettings.file().writeAsStringSync(whole.substring(0, 20));
      // No backup exists: nothing ever loaded successfully on this machine.
      expect(AppSettings.backupFile().existsSync(), isFalse);

      final after = AppSettings();
      await after.load();
      expect(after.loadFailed, isTrue);
      expect(after.loadError, isNotEmpty);

      // This is the moment the loss used to become permanent — any save from anywhere.
      await after.save();

      expect(AppSettings.file().readAsStringSync(), whole.substring(0, 20),
          reason: 'het kapotte bestand is het enige spoor van de wachtwoorden — laat het staan');
    });

    test('and typing them again repairs it — the guard has to end somewhere', () async {
      await seeded();
      if (AppSettings.backupFile().existsSync()) AppSettings.backupFile().deleteSync();
      final whole = AppSettings.file().readAsStringSync();
      AppSettings.file().writeAsStringSync(whole.substring(0, 20));

      final after = AppSettings();
      await after.load();
      expect(after.loadFailed, isTrue);

      // What the Save button in Settings does: the values on screen came from the fields, not from
      // a failed load, so writing them is a repair rather than the loss the guard exists for.
      after
        ..soulseekUser = 'saber'
        ..soulseekPass = 'nieuwgeheim'
        ..forgetLoadFailure();
      await after.save();

      final repaired = AppSettings();
      await repaired.load();
      expect(repaired.loadFailed, isFalse);
      expect(repaired.soulseekPass, 'nieuwgeheim');
    });

    test('a readable file full of nothing does NOT replace the spare', () async {
      // The gap the Windows check found. A stray `AppSettings().save()` — a test, a probe, any code
      // path that builds a fresh one — writes valid JSON with every field empty. That loads without
      // complaint, so loadFailed stays false and the guard above never fires. If the spare were
      // then overwritten too, both copies would be gone and nothing would have gone wrong loudly.
      await seeded();
      await AppSettings().load(); // makes the spare
      expect(AppSettings.backupFile().existsSync(), isTrue);

      await (AppSettings()..forgetLoadFailure()).save(); // the accident
      expect(jsonDecode(AppSettings.file().readAsStringSync())['soulseek_pass'], '');

      await AppSettings().load(); // the start that used to finish the job

      final spare = jsonDecode(AppSettings.backupFile().readAsStringSync()) as Map<String, dynamic>;
      expect(spare['soulseek_pass'], 'geheim',
          reason: 'de oudere, vollere kopie blijft staan — dat is waar hij voor is');
      expect(spare['rutracker_pass'], 'ookgeheim');
    });

    test('and losing one credential on purpose still refreshes it', () async {
      // Equal or fuller replaces, so an ordinary edit keeps the spare current. Only a file that
      // lost something is refused, and then only until it is filled in again.
      await seeded();
      await AppSettings().load();

      final edit = AppSettings();
      await edit.load();
      edit.torboxToken = 'nieuwe-sleutel';
      await edit.save();
      await AppSettings().load();

      expect(jsonDecode(AppSettings.backupFile().readAsStringSync())['torbox_token'],
          'nieuwe-sleutel');
    });

    test('and it says so, instead of looking like a fresh install', () async {
      AppSettings.file().writeAsStringSync('{niet eens json');
      final s = AppSettings();
      await s.load();
      expect(s.loadFailed, isTrue,
          reason: 'stil terugvallen op lege velden is precies hoe dit onopgemerkt bleef');
    });
  });

  group('a probe must not become the truth', () {
    test('a read-only copy never reaches the disk', () async {
      await seeded();

      // What the "Test verbindingen" button builds: a throwaway carrying only the two fields it is
      // checking. It has never seen the TIDAL tokens, the LAN token or the music folder.
      final probe = AppSettings()
        ..readOnly = true
        ..rutrackerUser = 'iemand anders';
      await probe.save();

      final real = AppSettings();
      await real.load();
      expect(real.rutrackerUser, 'saber');
      expect(real.musicRoot, r'D:\Flac music 2024', reason: 'de probe kende dit veld niet eens');
    });
  });

  group('what the file actually holds', () {
    test('every credential round-trips', () async {
      final s = await seeded();
      s
        ..discogsToken = 'dg'
        ..lastfmKey = 'lf'
        ..tidalAccessToken = 'ta'
        ..tidalRefreshToken = 'tr'
        ..tidalExpiry = 123
        ..soulseekPort = 2234
        ..lanToken = 'lan'
        ..serverId = 'srv';
      await s.save();

      final raw = jsonDecode(AppSettings.file().readAsStringSync()) as Map<String, dynamic>;
      final again = AppSettings();
      await again.load();

      for (final key in raw.keys) {
        expect(jsonDecode(jsonEncode(again.toJson()))[key], raw[key], reason: key);
      }
    });
  });

  group('een net ingetypte sleutel staat meteen op twee plekken', () {
    // Saber op 12-09-2026: "zorg dat de app deze altijd onthoudt", over de AI-sleutel. Die stond
    // keurig in settings.json (108 tekens, 18:35) terwijl settings.bak.json van 09:33 was en er
    // niets van wist: alleen load() verving de reservekopie. Tussen "jij drukt op Bewaren" en "de
    // app start de volgende keer" bestond elke verse sleutel dus maar op EEN plek.
    test('DE KERN: opslaan werkt de reservekopie meteen bij', () async {
      final s = await seeded();
      expect(AppSettings.backupFile().existsSync(), isTrue, reason: 'geen reservekopie na opslaan');

      s.anthropicKey = 'sk-ant-api03-verzonnen';
      await s.save();

      final spare = jsonDecode(AppSettings.backupFile().readAsStringSync()) as Map<String, dynamic>;
      expect(spare['anthropic_key'], 'sk-ant-api03-verzonnen',
          reason: 'de sleutel stond alleen in settings.json en zou bij herstel verdwijnen');
      expect(spare['soulseek_pass'], 'geheim', reason: 'en de rest mag er niet bij inschieten');
    });

    test('DE VAL: een lege opslag maakt de reservekopie niet leeg', () async {
      // Een bestand vol lege strings is geldige JSON. Zonder de grendel zou een verdwaalde
      // AppSettings().save() de reservekopie met blanco's overschrijven - precies de verliesvorm
      // waar dit bestand tegen verdedigt.
      await seeded();
      final blanco = AppSettings();
      await blanco.load(); // leest wat er staat, zodat loadFailed niet in de weg zit
      blanco.soulseekPass = '';
      blanco.rutrackerPass = '';
      blanco.rutrackerCookie = '';
      blanco.torboxToken = '';
      blanco.musicRoot = '';
      blanco.soulseekUser = '';
      blanco.rutrackerUser = '';
      await blanco.save();

      final spare = jsonDecode(AppSettings.backupFile().readAsStringSync()) as Map<String, dynamic>;
      expect(spare['soulseek_pass'], 'geheim',
          reason: 'de reservekopie is leeggelopen en dat is niet meer terug te draaien');
    });
  });
}
