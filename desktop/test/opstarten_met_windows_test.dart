// Vanzelf opstarten met Windows (Saber, 19-12-2026: "ah ja dat is een idee"; zijn keuze: klein in de taakbalk). De
// pc is de bron van gsm, tv en speakers, en stond na een nacht uit zonder DebridMusic.
import 'dart:io';

import 'package:debridmusic/herstart.dart';
import 'package:debridmusic/opstarten_met_windows.dart';
import 'package:debridmusic/ui/opstart_keuze.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Een namaakregister: antwoordt zoals reg.exe op deze pc (19-12-2026 afgelezen).
class _Register {
  String? run;
  String? goedgekeurd;
  bool weigert = false;
  final oproepen = <List<String>>[];

  Future<ProcessResult> voer(List<String> a) async {
    oproepen.add(a);
    ProcessResult uit(int code, [String tekst = '']) => ProcessResult(1, code, tekst, '');
    final inRun = a[1] == kRunSleutel;
    expect(inRun || a[1] == kGoedgekeurdSleutel, isTrue, reason: 'een onbekende sleutel: ${a[1]}');
    switch (a[0]) {
      case 'query':
        final w = inRun ? run : goedgekeurd;
        if (w == null) return uit(1);
        return uit(0, '\r\n${a[1]}\r\n    DebridMusic    ${inRun ? 'REG_SZ' : 'REG_BINARY'}    $w\r\n\r\n');
      case 'add':
        expect(inRun, isTrue, reason: 'wat je in Taakbeheer koos, blijft van jou');
        if (weigert) return uit(1);
        run = a[a.indexOf('/d') + 1];
        return uit(0);
      case 'delete':
        expect(inRun, isTrue, reason: 'wat je in Taakbeheer koos, blijft van jou');
        if (weigert) return uit(1);
        run = null;
        return uit(0);
    }
    fail('onbekende opdracht ${a[0]}');
  }
}

const _exe = r'C:\Users\x y\AppData\Local\Programs\DebridMusic\debridmusic.exe';

void main() {
  late _Register reg;
  late OpstartenMetWindows opstart;
  setUp(() {
    reg = _Register();
    opstart = OpstartenMetWindows(reg: reg.voer, exe: _exe);
  });

  group('het register', () {
    test('standaard uit, en aanzetten schrijft de app met de vlag, tussen aanhalingstekens', () async {
      expect(await opstart.lees(), OpstartStand.uit);
      expect(await opstart.zet(true), OpstartStand.aan);
      expect(reg.run, '"$_exe" $kMetWindowsVlag');
      expect(await opstart.lees(), OpstartStand.aan);
    });

    test('uitzetten haalt hem weg, en nog eens uitzetten is geen fout', () async {
      await opstart.zet(true);
      expect(await opstart.zet(false), OpstartStand.uit);
      expect(reg.run, isNull);
      expect(await opstart.zet(false), OpstartStand.uit);
    });

    test('uitgezet in Taakbeheer: zo staat het er ook, en de app draait dat niet terug', () async {
      await opstart.zet(true);
      reg.goedgekeurd = '03000000CC0F4658FE4FDC01';
      expect(await opstart.lees(), OpstartStand.tegengehouden);
      expect(await opstart.zet(true), OpstartStand.tegengehouden);
      reg.goedgekeurd = '020000000000000000000000';
      expect(await opstart.lees(), OpstartStand.aan);
    });

    test('een oud vinkje in Taakbeheer zonder opstartregel is gewoon uit', () async {
      reg.goedgekeurd = '03000000CC0F4658FE4FDC01';
      expect(await opstart.lees(), OpstartStand.uit);
    });

    test('Windows weigert: de stand blijft wat ze is', () async {
      reg.weigert = true;
      expect(await opstart.zet(true), OpstartStand.uit);
    });

    test('reg.exe zelf ontbreekt of hangt: uit, geen fout', () async {
      final stuk = OpstartenMetWindows(reg: (_) async => throw const ProcessException('reg', []), exe: _exe);
      expect(await stuk.lees(), OpstartStand.uit);
      expect(await stuk.zet(true), OpstartStand.uit);
    });
  });

  group('de schakelaar', () {
    Future<void> toon(WidgetTester t, {Size maat = const Size(480, 400), bool? bijDeKlok}) async {
      t.view.physicalSize = maat;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OpstartKeuze(opstart: opstart, bijDeKlok: bijDeKlok)))));
      await t.pumpAndSettle();
    }

    bool aan(WidgetTester t) => t.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

    testWidgets('toont wat Windows zegt, en zet het om', (t) async {
      await toon(t);
      expect(find.text('Opstarten met Windows'), findsOneWidget);
      expect(aan(t), isFalse);
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      expect(aan(t), isTrue);
      expect(reg.run, contains(kMetWindowsVlag));
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      expect(aan(t), isFalse);
      expect(reg.run, isNull);
    });

    testWidgets('houdt Windows het tegen, dan staat er waar je het aanzet', (t) async {
      reg
        ..run = '"$_exe" $kMetWindowsVlag'
        ..goedgekeurd = '03000000CC0F4658FE4FDC01';
      await toon(t);
      expect(aan(t), isFalse);
      expect(find.textContaining('Apps → Opstarten'), findsOneWidget);
    });

    // Saber, 21-12-2026: "Ja" op "bij het opstarten met Windows enkel het icoontje, in plaats van klein in de
    // taakbalk?"
    testWidgets('zegt waar hij staat: bij de klok op de pc die de bron is, anders klein in de taakbalk', (t) async {
      await toon(t, bijDeKlok: true);
      expect(find.textContaining('icoontje bij de klok'), findsOneWidget);
      expect(find.textContaining('taakbalk'), findsNothing);
      await toon(t, bijDeKlok: false);
      expect(find.textContaining('klein in de taakbalk'), findsOneWidget);
      expect(find.textContaining('bij de klok'), findsNothing);
      // Geen keuze meegegeven en geen icoontje (zoals hier in de toets): de taakbalk.
      await toon(t);
      expect(find.textContaining('klein in de taakbalk'), findsOneWidget);
    });

    testWidgets('lukt het niet, dan zegt hij dat', (t) async {
      reg.weigert = true;
      await toon(t);
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      expect(aan(t), isFalse);
      expect(find.textContaining('lukte niet'), findsOneWidget);
    });
  });

  group('een tweede kopie', () {
    test('het slot is bezet zolang iemand het houdt, en daarna vrij; niemand krijgt een klop', () async {
      var geklopt = 0;
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((k) {
        geklopt++;
        k.destroy();
      });
      expect(await slotIsBezet(s.port), isTrue);
      final poort = s.port;
      await s.close();
      expect(await slotIsBezet(poort), isFalse);
      expect(geklopt, 0);
    });

    test('een poort die Windows uitsluit is niet bezet: dan start de app gewoon', () async {
      expect(
          await slotIsBezet(1,
              binden: (_) async => throw const SocketException('nee', osError: OSError('toegang', 10013))),
          isFalse);
    });
  });

  group('de bron', () {
    String lees(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');
    String kaal(String code) => code.split('\n').map((r) => r.replaceFirst(RegExp(r'//.*$'), '')).join('\n');

    test('main: klein gestart betekent geen tonen en geen vullen, en geen klop bij een draaiende app', () {
      final m = lees('lib/main.dart');
      expect(m, contains('if (_kleinGestart) return;'));
      expect(m, contains('if (_isDesktop && !_kleinGestart) {'));
      expect(m, contains('_kleinGestart = Platform.isWindows && args.contains(kMetWindowsVlag);'));
      expect(m.indexOf('_kleinGestart = Platform.isWindows'), lessThan(m.indexOf('await _claimSingleInstance(')));
      final slot = m.substring(m.indexOf('Future<bool> _claimSingleInstance('));
      expect(slot.indexOf('if (_kleinGestart && await slotIsBezet(_instancePort)) return false;'),
          allOf(isNonNegative, lessThan(slot.indexOf('Socket.connect('))));
      expect(m, contains('if (Platform.isWindows) const OpstartKeuze(),'));
    });

    test('de runner kent dezelfde vlag, en toont het venster dan klein, en groot bij het openen', () {
      final hoofd = lees('windows/runner/main.cpp');
      expect(hoofd, contains('"$kMetWindowsVlag"'));
      expect(hoofd.indexOf('window.StartKlein('), lessThan(hoofd.indexOf('window.Create(')));
      final w = lees('windows/runner/win32_window.cpp');
      final show = kaal(w.substring(w.indexOf('bool Win32Window::Show() {')));
      final klein = show.indexOf('if (klein_starten_)');
      expect(klein, greaterThan(show.indexOf('if (was_zichtbaar)')));
      final tak = show.substring(klein, show.indexOf('const int stand'));
      expect(tak, contains('SW_SHOWMINNOACTIVE'));
      expect(tak, contains('WPF_RESTORETOMAXIMIZED'));
      expect(tak, contains('return '));
      // SetFocus haalt een nog onzichtbaar venster naar voren (GEMETEN 19-12-2026: een seconde lang gingen je toetsen
      // erheen). Weglaten kan niet: zonder vindt `window_manager` zijn venster niet. Dus: teruggeven, en dan opnieuw.
      final kind = kaal(w.substring(w.indexOf('void Win32Window::SetChildContent(')));
      final eerst = kind.indexOf('SetFocus(child_content_)');
      final terug = kind.indexOf('::SetForegroundWindow(vorige_voorgrond_)');
      expect(eerst, greaterThan(0));
      expect(terug, greaterThan(eerst));
      expect(kind.indexOf('SetFocus(child_content_)', terug), greaterThan(terug));
    });

    // Saber, 21-12-2026: met Windows gestart staat DebridMusic alleen als icoontje bij de klok, niet in de taakbalk.
    test('gestart met Windows gaat het venster naar het icoontje, maar pas als dat er staat', () {
      final w = kaal(lees('windows/runner/win32_window.cpp'));
      final show = w.substring(w.indexOf('bool Win32Window::Show() {'));
      final tak = show.substring(show.indexOf('if (klein_starten_)'), show.indexOf('const int stand'));
      // Eerst klein (tekenvlak 0x0, Dart hoort "weg", herstellen is groot), en dan pas verbergen.
      expect(tak.indexOf('NaKleinStarten();'), greaterThan(tak.indexOf('::SetWindowPlacement(venster, &plek)')));
      expect(tak.indexOf('return true;'), greaterThan(tak.indexOf('NaKleinStarten();')));
      expect(lees('windows/runner/win32_window.h'), contains('virtual void NaKleinStarten() {}'));

      final f = kaal(lees('windows/runner/flutter_window.cpp'));
      String functie(String kop) {
        final begin = f.indexOf(kop);
        expect(begin, isNonNegative, reason: kop);
        return f.substring(begin, f.indexOf('\n}\n', begin));
      }

      // Alleen met een icoontje dat Windows aannam; anders wachten tot het er is.
      final na = functie('void FlutterWindow::NaKleinStarten() {');
      expect(na, contains('if (icoon_ && icoon_->Staat()) {\n    NaarDeKlokBijStart();\n    return;'));
      expect(na, contains('wacht_op_icoon_ = true;'));
      // Alleen een venster dat nog klein en zichtbaar is: wie het intussen opende of sloot, houdt wat hij koos.
      final naar = functie('void FlutterWindow::NaarDeKlokBijStart() {');
      final verberg = naar.indexOf('::ShowWindow(venster, SW_HIDE);');
      expect(verberg, isNonNegative);
      for (final eerst in [
        'wacht_op_icoon_ = false;',
        'moet_dicht_',
        '::IsIconic(venster) == FALSE',
        '::IsWindowVisible(venster) == FALSE',
      ]) {
        expect(naar.indexOf(eerst), allOf(isNonNegative, lessThan(verberg)), reason: eerst);
      }
      // Komt het icoontje later (de taakbalk was er nog niet), dan gaat het venster alsnog.
      final maak = functie('void FlutterWindow::MaakIcoon() {');
      expect(maak, contains('icoon_->BijGezet([this]() {\n    if (wacht_op_icoon_) {\n      NaarDeKlokBijStart();'));
      expect(f, contains('if (wacht_op_icoon_ && message == WM_SIZE && wparam != SIZE_MINIMIZED) {\n'
          '    wacht_op_icoon_ = false;'));

      // Het icoontje meldt elke keer dat Windows het aannam, ook na opnieuw proberen.
      final i = kaal(lees('windows/runner/icoon.cpp'));
      final zet = i.substring(i.indexOf('bool Icoon::Zet() {'), i.indexOf('void Icoon::Weg() {'));
      final gelukt = zet.substring(zet.indexOf('if (staat_) {'), zet.indexOf('} else if (pogingen_'));
      expect(gelukt, contains('if (bij_gezet_) {\n      bij_gezet_();'));
      expect(lees('windows/runner/icoon.h'), contains('bool Staat() const { return staat_; }'));
    });

    test('de installer ruimt de opstartregel op bij het verwijderen', () {
      final y = lees('../.github/workflows/windows_build.yml');
      expect(y, contains('CurUninstallStepChanged'));
      expect(y, contains(r"'Software\Microsoft\Windows\CurrentVersion\Run', '" "$kRunNaam'"));
    });
  });
}
