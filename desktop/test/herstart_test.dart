// De app herstart zichzelf als het beeld voorgoed bevroren is, en de muziek speelt verder (Saber, 05-12-2026: "loopt
// vast"). De tekendraad hing in het stuurprogramma (RivaTuner + NVIDIA, nadat het enige scherm van de bus viel), en
// alleen een nieuwe start tekent dan weer. Zie lib/herstart.dart.
import 'dart:async';
import 'dart:io';

import 'package:debridmusic/herstart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('herstart_'));
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  String pad(String naam) => '${map.path}${Platform.pathSeparator}$naam';
  const t0 = 1764920000000;

  group('het batchbestandje', () {
    test('DE KERN: wacht tot het oude proces weg is, en start dan de app', () {
      final b = herstartBatch(pid: 35796, exe: r'C:\Users\saber\AppData\Local\Programs\DebridMusic\debridmusic.exe');
      final regels = b.split('\r\n');
      expect(regels.first, '@echo off');
      expect(b, contains('tasklist /FI "PID eq 35796" /NH 2>nul | find " 35796 " >nul || goto start'),
          reason: 'het pid tussen spaties: 3579 mag niet in 35796 gevonden worden');
      expect(b, contains('goto wacht'));
      expect(regels.indexOf(':start'), greaterThan(regels.indexOf(':wacht')));
      expect(b, endsWith('start "" "C:\\Users\\saber\\AppData\\Local\\Programs\\DebridMusic\\debridmusic.exe"\r\n'));
    });

    test('nooit eeuwig wachten: na 30 rondes start hij toch', () {
      final b = herstartBatch(pid: 1, exe: 'x.exe');
      expect(b, contains('set /a n+=1'));
      expect(b, contains('if %n% geq 30 goto start'));
    });

    test('ping en niet timeout: timeout weigert zonder console, en dit bestandje draait losgekoppeld', () {
      final b = herstartBatch(pid: 1, exe: 'x.exe');
      expect(b, contains('ping -n 2 127.0.0.1 >nul'));
      expect(b, isNot(contains('timeout')));
    });

    test('een % in het pad wordt %%, anders leest cmd het als een variabele', () {
      expect(herstartBatch(pid: 1, exe: r'D:\100% muziek\app.exe'), contains(r'start "" "D:\100%% muziek\app.exe"'));
    });

    test('Windows-regeleinden', () {
      final b = herstartBatch(pid: 1, exe: 'x.exe');
      expect(b.replaceAll('\r\n', ''), isNot(contains('\n')));
    });
  });

  group('het briefje', () {
    test('DE KERN: geschreven, gelezen, en daarna weg (het geldt één start)', () async {
      await schrijfBriefje(map.path, pad: r'D:\m\a.flac', plekMs: 83500, nuMs: t0);
      final b = await leesBriefje(map.path, nuMs: t0 + 15000);
      expect(b, isNotNull);
      expect(b!.pad, r'D:\m\a.flac');
      expect(b.plekMs, 83500);
      expect(b.opMs, t0);
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
      expect(await leesBriefje(map.path, nuMs: t0 + 16000), isNull);
    });

    test('ouder dan drie minuten: een overblijfsel, er speelt niets vanzelf (en weg)', () async {
      await schrijfBriefje(map.path, pad: 'a.flac', plekMs: 1, nuMs: t0);
      expect(await leesBriefje(map.path, nuMs: t0 + kBriefjeGeldig.inMilliseconds), isNotNull);
      await schrijfBriefje(map.path, pad: 'a.flac', plekMs: 1, nuMs: t0);
      expect(await leesBriefje(map.path, nuMs: t0 + kBriefjeGeldig.inMilliseconds + 1), isNull);
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
    });

    test('uit de toekomst (een klok die terugsprong) of zonder pad: niets', () async {
      await schrijfBriefje(map.path, pad: 'a.flac', plekMs: 1, nuMs: t0);
      expect(await leesBriefje(map.path, nuMs: t0 - 1), isNull);
      await schrijfBriefje(map.path, pad: '', plekMs: 1, nuMs: t0);
      expect(await leesBriefje(map.path, nuMs: t0), isNull);
    });

    test('onleesbaar of afwezig: niets, en een kapot briefje blijft niet liggen', () async {
      expect(await leesBriefje(map.path, nuMs: t0), isNull);
      File(pad(kBriefjeNaam)).writeAsStringSync('{kapot');
      expect(await leesBriefje(map.path, nuMs: t0), isNull);
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
    });

    test('verder spelen alleen als hetzelfde nummer vooraan staat', () {
      const b = (pad: 'a.flac', plekMs: 5000, opMs: t0);
      expect(speeltVerder(b, 'a.flac'), isTrue);
      expect(speeltVerder(b, 'b.flac'), isFalse, reason: 'een radio komt niet terug; dan gepauzeerd');
      expect(speeltVerder(b, null), isFalse);
      expect(speeltVerder(null, 'a.flac'), isFalse);
    });
  });

  group('herstarten', () {
    late List<String> gebeurd;
    late List<String> log;

    Future<String> herstart({
      ({String pad, int plekMs})? speelt,
      Future<void> Function()? bewaar,
      bool sluitAl = false,
      int nu = t0,
      Duration bewaarHoogstens = kBewaarHoogstens,
    }) =>
        herstartZelf(
          map: map.path,
          speelt: () => speelt,
          bewaar: bewaar ??
              () async {
                gebeurd.add('bewaard');
              },
          sluitAl: () => sluitAl,
          log: log.add,
          exe: r'C:\app\debridmusic.exe',
          eigenPid: 4242,
          startBatch: (bat) async => gebeurd.add('gestart ${bat.path}'),
          stopZelf: () => gebeurd.add('gestopt'),
          nuMs: () => nu,
          bewaarHoogstens: bewaarHoogstens,
        );

    setUp(() {
      gebeurd = [];
      log = [];
    });

    test('DE KERN: briefje, bewaren, de nieuwe start klaarzetten, en pas dan stoppen', () async {
      final uit = await herstart(speelt: (pad: r'D:\m\a.flac', plekMs: 61000));
      expect(uit, 'herstart');
      final bat = pad('herstart.bat');
      expect(gebeurd, ['bewaard', 'gestart $bat', 'gestopt'], reason: 'stoppen als laatste: anders start er niets');
      expect(File(bat).readAsStringSync(), herstartBatch(pid: 4242, exe: r'C:\app\debridmusic.exe'));
      final b = await leesBriefje(map.path, nuMs: t0 + 10000);
      expect(b?.pad, r'D:\m\a.flac');
      expect(b?.plekMs, 61000);
      expect(log.first, contains('beeld voorgoed bevroren'));
      expect(log.last, contains('deze kopie stopt nu'));
    });

    test('speelde er niets: geen briefje, en na de start blijft het gepauzeerd', () async {
      await herstart();
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
      expect(gebeurd.last, 'gestopt');
    });

    test('NOOIT IN EEN KRINGETJE: binnen het uur geen tweede herstart', () async {
      await herstart();
      gebeurd.clear();
      final uit = await herstart(nu: t0 + kHerstartRust.inMilliseconds - 1);
      expect(uit, contains('geleden'));
      expect(gebeurd, isEmpty, reason: 'niets bewaard, niets gestart, niets gestopt');
      expect(log.last, startsWith('herstart: NIET'));
      final weer = await herstart(nu: t0 + kHerstartRust.inMilliseconds);
      expect(weer, 'herstart');
      expect(gebeurd.last, 'gestopt');
    });

    test('een geweigerde herstart schrijft geen briefje (er volgt geen start die het leest)', () async {
      await herstart();
      await herstart(speelt: (pad: 'a.flac', plekMs: 1), nu: t0 + 1000);
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
    });

    test('bewaren dat faalt of blijft hangen houdt de herstart niet tegen', () async {
      await herstart(bewaar: () async => throw StateError('schijf vol'));
      expect(gebeurd.last, 'gestopt');
      expect(log.any((r) => r.contains('bewaren niet helemaal gelukt')), isTrue);
      gebeurd.clear();
      await herstart(
        bewaar: () => Completer<void>().future,
        nu: t0 + kHerstartRust.inMilliseconds,
        bewaarHoogstens: const Duration(milliseconds: 50),
      );
      expect(gebeurd.last, 'gestopt');
    });

    test('HET KRUISJE IS AL GEGEVEN: geen nieuwe start, alleen stoppen (ook binnen de rust)', () async {
      final uit = await herstart(speelt: (pad: 'a.flac', plekMs: 1), sluitAl: true);
      expect(uit, 'gestopt');
      expect(gebeurd, ['gestopt'], reason: 'niet bewaren (dat deed het kruisje), niets starten');
      expect(File(pad('herstart.bat')).existsSync(), isFalse);
      expect(File(pad(kBriefjeNaam)).existsSync(), isFalse);
      expect(File(pad(kLaatsteHerstartNaam)).existsSync(), isFalse, reason: 'geen herstart, dus geen rust');
      expect(log.single, contains('het kruisje is al gegeven'));
      await herstart();
      gebeurd.clear();
      await herstart(nu: t0 + 1000, sluitAl: true);
      expect(gebeurd, ['gestopt'], reason: 'de rust van een uur houdt het stoppen niet tegen');
    });

    test('de rust is een uur: een nieuwe start hielp niet zolang RivaTuner vastzat (Sabers keuze, 05-12-2026)', () {
      expect(kHerstartRust, const Duration(hours: 1));
    });

    test('de rust staat op schijf: ook een nieuwe start (een nieuw proces) houdt zich eraan', () async {
      await herstart();
      expect(File(pad(kLaatsteHerstartNaam)).readAsStringSync(), '$t0');
    });
  });

  group('aangesloten', () {
    test('de bewaker op de pc herstart, alleen op Windows; de start hervat na de teruggezette rij', () {
      final bron = File('lib/main.dart').readAsStringSync();
      expect(bron,
          contains('herstart: Platform.isWindows ? () => _herstartNaBevroren(library, soulseek, player, startLog) : null,'));
      final terug = bron.indexOf("await fase('player.restore', () => player.restore(library.trackByPath));");
      expect(terug, greaterThan(0));
      expect(bron.indexOf('await _hervatNaHerstart(player, startLog);', terug), greaterThan(terug));
      expect(bron, contains('await player.bewaarPlekNu();'));
      expect(bron, contains('await afsluiten(library, soulseek);'));
      expect(bron, contains('sluitAl: () => _sluiter?._bezig ?? false,'));
      expect(bron, contains('player.speelAf();'));
    });

    test('DE WAAKHOND VAN HET SLUITEN: hangt het opruimen, dan stopt de runner het proces zelf (05-12 09:38)', () {
      final bron = File('windows/runner/flutter_window.cpp').readAsStringSync().replaceAll('\r\n', '\n');
      final begin = bron.indexOf('void FlutterWindow::OnDestroy() {');
      final eind = bron.indexOf('\n}\n', begin);
      expect(begin, greaterThan(0));
      final weg = bron.substring(begin, eind);
      final hond = weg.indexOf('  if (flutter_controller_) {\n    ::CloseHandle(::CreateThread(');
      expect(hond, greaterThan(0), reason: 'alleen met een controller: Create roept OnDestroy ook aan vóór er iets is');
      expect(weg.indexOf('::Sleep(kSluitenHoogstensMs);', hond), greaterThan(hond));
      expect(weg.indexOf('::TerminateProcess(::GetCurrentProcess(), 0);', hond), greaterThan(hond));
      expect(hond, lessThan(weg.indexOf('tearing_down_ = true;')), reason: 'vóór het opruimen, dat is wat hangt');
      expect(hond, lessThan(weg.indexOf('flutter_controller_ = nullptr;')));
      final kop = File('windows/runner/flutter_window.h').readAsStringSync();
      expect(kop, contains('constexpr DWORD kSluitenHoogstensMs = 6000;'),
          reason: 'ruim boven een gewoon einde (onder een seconde), kort genoeg om niet als vastloper te voelen');
    });

    test('de runner schrijft op of RivaTuner in de app haakt, en opnieuw zodra dat verandert', () {
      final bron = File('windows/runner/flutter_window.cpp').readAsStringSync();
      expect(bron, contains('if (na >= 3000ull && (rtss_ < 0 || na - rtss_gekeken_ >= 10000ull)) {'));
      expect(bron, contains('::GetModuleHandleW(L"RTSSHooks64.dll") != nullptr'));
      expect(bron, contains('if (nu != rtss_) {'));
      final scherm = bron.indexOf('if (message == WM_DISPLAYCHANGE) {');
      expect(bron.indexOf('RTSSHooks64.dll'), lessThan(scherm), reason: 'bij elk bericht, vóór alles wat terugkeert');
    });

    test('de runner schrijft een schermwissel altijd op, niet alleen de eerste dertig seconden', () {
      final bron = File('windows/runner/flutter_window.cpp').readAsStringSync();
      final scherm = bron.indexOf('if (message == WM_DISPLAYCHANGE) {');
      expect(scherm, greaterThan(0));
      expect(scherm, lessThan(bron.indexOf('if (logregels_ >= 60 || na > 30000ull) {')));
      expect(bron, contains('schermregels_ < 200'));
    });
  });
}
