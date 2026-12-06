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

  // Het slot van de enige kopie (een poort op 127.0.0.1). Na een herstart houdt de vorige kopie het misschien nog
  // even vast; de nieuwe wacht dan, in plaats van zich meteen weer af te sluiten. Een ander slot in hetzelfde proces
  // wordt net zo geweigerd als een ander proces (gemeten), dus dit speelt de echte toestand na.
  group('het slot', () {
    Future<ServerSocket> houder() => ServerSocket.bind(InternetAddress.loopbackIPv4, 0);

    test('DE KERN: na een herstart wacht de nieuwe kopie tot de vorige het slot loslaat', () async {
      final oud = await houder();
      final log = <String>[];
      final klok = Stopwatch()..start();
      final nieuw = neemSlot(oud.port, naHerstart: true, tussen: const Duration(milliseconds: 50), log: log.add);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await oud.close();
      final s = await nieuw;
      expect(s, isNotNull, reason: 'het slot kwam vrij binnen de wachttijd');
      expect(klok.elapsedMilliseconds, greaterThanOrEqualTo(550), reason: 'niet vóór de vorige kopie losliet');
      expect(log.single, startsWith('na herstart: het slot na '));
      await s!.close();
    });

    test('een gewone tweede start wacht niet: die haalt het venster van de draaiende kopie naar voren', () async {
      final oud = await houder();
      final klok = Stopwatch()..start();
      final log = <String>[];
      expect(await neemSlot(oud.port, log: log.add), isNull);
      expect(klok.elapsedMilliseconds, lessThan(1000));
      expect(log, isEmpty);
      await oud.close();
    });

    test('nooit eeuwig: houdt de vorige het slot te lang, dan geeft de nieuwe het op', () async {
      final oud = await houder();
      final log = <String>[];
      final klok = Stopwatch()..start();
      final s = await neemSlot(oud.port,
          naHerstart: true,
          wachtHoogstens: const Duration(milliseconds: 400),
          tussen: const Duration(milliseconds: 50),
          log: log.add);
      expect(s, isNull);
      expect(klok.elapsedMilliseconds, greaterThanOrEqualTo(400));
      expect(log.single, contains('opgegeven'));
      await oud.close();
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('een vrij slot is meteen het onze, ook na een herstart', () async {
      final vrij = await houder();
      final poort = vrij.port;
      await vrij.close();
      final s = await neemSlot(poort, naHerstart: true);
      expect(s, isNotNull);
      await s!.close();
    });

    test('een poort die Windows uitsluit (10013) wordt niet vrij door te wachten: meteen opgegeven', () async {
      final log = <String>[];
      final klok = Stopwatch()..start();
      var pogingen = 0;
      final s = await neemSlot(47829,
          naHerstart: true,
          tussen: const Duration(milliseconds: 50),
          log: log.add,
          binden: (_) async {
            pogingen++;
            throw const SocketException('bind', osError: OSError('toegang geweigerd', 10013));
          });
      expect(s, isNull);
      expect(pogingen, 1, reason: 'geen 30 s wachten op een kopie die er niet is');
      expect(klok.elapsedMilliseconds, lessThan(1000));
      expect(log.single, contains('niet te nemen (10013'));
    });

    test('in gebruik: 10048 (Windows, gemeten), 98 (Linux), 48 (macOS) en een tweede bind in dit proces', () async {
      for (final c in [10048, 98, 48, -1]) {
        expect(slotBezet(SocketException('bind', osError: OSError('x', c))), isTrue, reason: '$c');
      }
      for (final c in [10013, 13, 10049]) {
        expect(slotBezet(SocketException('bind', osError: OSError('x', c))), isFalse, reason: '$c');
      }
      expect(slotBezet(const SocketException('bind')), isFalse, reason: 'zonder code: niet wachten');
      // En zoals de toetsen hierboven het nabootsen: hetzelfde proces, hetzelfde slot — dat moet "in gebruik" zijn.
      final oud = await houder();
      try {
        await ServerSocket.bind(InternetAddress.loopbackIPv4, oud.port);
        fail('een tweede bind lukte');
      } on SocketException catch (e) {
        expect(slotBezet(e), isTrue, reason: 'code ${e.osError?.errorCode}');
      } finally {
        await oud.close();
      }
    });

    test('de wachttijd is 30 s: ruim boven het stoppen van een kopie (TerminateProcess: meteen)', () {
      expect(kSlotWachtHoogstens, const Duration(seconds: 30));
      expect(kNaHerstartVlag, '--na-herstart');
    });

    // Losgekoppeld gestart erft een kind het slot niet: na het sluiten in de ouder is de poort weer vrij, terwijl het
    // kind nog leeft. Anders zou de nieuwe kopie (het kind van de oude) het slot nooit krijgen.
    test('ECHT OP WINDOWS: een losgekoppeld gestart kind houdt het slot niet vast', () async {
      final oud = await houder();
      final poort = oud.port;
      final kind = await startLos('ping', ['-n', '20', '127.0.0.1']);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final r = await Process.run('tasklist', ['/FI', 'PID eq ${kind.pid}', '/NH', '/FO', 'CSV']);
        expect(r.stdout.toString(), contains('"${kind.pid}"'), reason: 'het kind leeft (anders bewijst deze toets niets)');
        await oud.close();
        final s = await neemSlot(poort);
        expect(s, isNotNull, reason: 'het kind erfde de poort niet');
        await s!.close();
      } finally {
        Process.killPid(kind.pid); // alleen dit kind, geen andere ping op de pc
      }
    }, skip: !Platform.isWindows);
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
      Future<void> Function(String exe, List<String> args)? start,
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
          start: start ?? (exe, args) async => gebeurd.add('gestart $exe ${args.join(' ')}'),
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
      expect(gebeurd, ['bewaard', r'gestart C:\app\debridmusic.exe --na-herstart', 'gestopt'],
          reason: 'de app zelf, met de vlag (de nieuwe kopie wacht dan op het slot); stoppen als laatste');
      expect(File(pad('herstart.bat')).existsSync(), isFalse, reason: 'geen batchbestandje meer');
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

    test('STARTEN MISLUKT: deze kopie blijft, en de rust telt niet (anders een uur bevroren)', () async {
      await expectLater(
          herstart(start: (_, __) async => throw const ProcessException('debridmusic.exe', [], 'weg', 2)),
          throwsA(isA<ProcessException>()),
          reason: 'de bewaker hoort het (warmtemeter.dart: "herstarten mislukt")');
      expect(gebeurd, ['bewaard'], reason: 'niet gestopt: zonder nieuwe kopie zou de app gewoon weg zijn');
      expect(File(pad(kLaatsteHerstartNaam)).existsSync(), isFalse,
          reason: 'over een minuut mag de bewaker het nog eens vragen');
      expect(log.last, contains('de nieuwe kopie starten lukte niet'));
      gebeurd.clear();
      expect(await herstart(nu: t0 + 60000), 'herstart', reason: 'de volgende vraag gaat gewoon door');
      expect(gebeurd.last, 'gestopt');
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

    test('de nieuwe kopie krijgt de vlag door, en wacht dan op het slot (main.dart en de runner)', () {
      final bron = File('lib/main.dart').readAsStringSync();
      expect(bron, contains('Future<void> main([List<String> args = const []]) async {'));
      // Vroeg: na de app-map (voor start.log), vóór het eerste opstartwerk dat in die map schrijft.
      final map = bron.indexOf('  await initAppPaths();\n');
      final wacht = bron.indexOf('  final vroegSlot = _isDesktop && args.contains(kNaHerstartVlag)\n'
          '      ? await neemSlot(_instancePort, naHerstart: true, log: _startRegel)\n');
      final werk = bron.indexOf('  await ruimAudioDbNaamgenotenOp(appDir);');
      expect(map, greaterThan(0));
      expect(wacht, greaterThan(map), reason: 'na de app-map');
      expect(werk, greaterThan(wacht), reason: 'vóór het opruimen, inlezen en loggen');
      expect(bron.indexOf('startHartslag(appDir);'), greaterThan(wacht));
      expect(bron, contains('if (!await _claimSingleInstance(vroeg: vroegSlot)) {'));
      expect(bron, contains('final server = vroeg ?? await neemSlot(_instancePort);'));
      final runner = File('windows/runner/main.cpp').readAsStringSync();
      expect(runner, contains('project.set_dart_entrypoint_arguments(std::move(command_line_arguments));'));
      expect(File('windows/runner/utils.cpp').readAsStringSync(), contains('for (int i = 1; i < argc; i++) {'),
          reason: 'alles na de programmanaam gaat naar Dart');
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
