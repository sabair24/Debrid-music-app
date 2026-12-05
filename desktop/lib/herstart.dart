// De app herstart zichzelf als het beeld voorgoed bevroren is, en de muziek speelt verder.
//
// **Waarom (Saber, 05-12-2026: "loopt vast").** Om 08:12:11 viel het enige scherm weg (de LG ULTRAGEAR aan
// DisplayPort, "surprise removed" in Kernel-PnP); om 08:13:04 kwam er geen beeld meer, en dat bleef zo. De app liep
// gewoon door. Een debugger (cdbX64 -pv, alleen-lezend) liet zien waarom: Flutters tekendraad hing in het afgeven van
// het beeld — flutter_windows → RTSSHooks64 (RivaTuner) → dxgi → d3d11 → nvwgf2umx → WaitForSingleObject — en twee
// minuten later met precies dezelfde stapel. Dat is een draad in het stuurprogramma, en die laat zich door niets in de
// app losmaken: het venster even van maat veranderen (venster.dart, `vensterLosmaken`) deed niets, en het kruisje ook
// niet, want afsluiten wacht op diezelfde draad. Een nieuwe start tekent wel. Op 27-11 stond het beeld zo 40 minuten.
//
// Sabers keuze: herstarten, en speelde er muziek, dan speelt die verder op dezelfde plek.
//
// **Hoe.** De bewaker van het beeld (warmtemeter.dart, `kijkBeeld`) roept [herstartZelf] aan als het losmaken niet
// hielp. Die schrijft een briefje ([schrijfBriefje]: welk nummer, waar), bewaart alles zoals bij het kruisje
// (`afsluiten`), zet een batchbestandje klaar dat wacht tot dit proces weg is en de app dan opnieuw start
// ([herstartBatch]), en stopt dit proces hard (`TerminateProcess`, zoals de tweede start in main.dart: een gewone
// `exit` wacht op de motor, en die wacht op de vastgelopen draad). De nieuwe start leest het briefje ([leesBriefje])
// en drukt op afspelen als hetzelfde nummer vooraan staat.
//
// **Nooit in een kringetje:** hoogstens één herstart per [kHerstartRust], bijgehouden op schijf
// ([kLaatsteHerstartNaam]), want een volgende start die net zo vastloopt zou anders elke halve minuut herstarten.
//
// **Een vangnet, geen genezing (05-12-2026, later die ochtend).** Een nieuwe start om 09:21 bevroor binnen 7 s op
// precies dezelfde plek, zolang RivaTuner draaide; met RivaTuner dicht tekende de start van 10:00 gewoon. De echte
// oplossing is dus een uitzondering voor debridmusic.exe in RivaTuner. Sabers keuze daarna: de herstart blijft, maar
// hoogstens één keer per uur, zodat een herstart die niet helpt de muziek niet steeds opnieuw onderbreekt. Of
// RivaTuner in de app haakt, staat sindsdien in start.log (de runner, `LogVensterBericht`).
library;

import 'dart:convert';
import 'dart:io';

/// Het briefje voor de volgende start: wat er speelde en waar.
const kBriefjeNaam = 'herstart_hervat.json';

/// Zo lang na de herstart geldt het briefje nog; daarna is het een overblijfsel en speelt er niets vanzelf.
const kBriefjeGeldig = Duration(minutes: 3);

/// Wanneer de app zichzelf voor het laatst herstartte (ms sinds 1970, als tekst).
const kLaatsteHerstartNaam = 'herstart_laatst.txt';

/// Hoogstens één herstart per zoveel tijd. Een uur: Sabers keuze van 05-12-2026, toen bleek dat een nieuwe start
/// niet helpt zolang RivaTuner vastzit.
const kHerstartRust = Duration(hours: 1);

/// Hoe lang het bewaren mag duren voor de herstart toch doorgaat.
const kBewaarHoogstens = Duration(seconds: 6);

/// Wat er speelde toen de app zichzelf herstartte.
typedef Hervatbriefje = ({String pad, int plekMs, int opMs});

String _in(String map, String naam) => '$map${Platform.pathSeparator}$naam';

/// Schrijft het briefje voor de volgende start.
Future<void> schrijfBriefje(String map, {required String pad, required int plekMs, required int nuMs}) async {
  await File(_in(map, kBriefjeNaam)).writeAsString(jsonEncode({'pad': pad, 'plekMs': plekMs, 'opMs': nuMs}));
}

/// Leest het briefje en gooit het weg (het geldt één start). Null als er geen is, of als het ouder is dan
/// [kBriefjeGeldig] of onleesbaar.
Future<Hervatbriefje?> leesBriefje(String map, {required int nuMs}) async {
  final f = File(_in(map, kBriefjeNaam));
  if (!await f.exists()) return null;
  try {
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    final pad = j['pad'] as String? ?? '';
    final op = (j['opMs'] as num?)?.toInt() ?? 0;
    if (pad.isEmpty || nuMs - op > kBriefjeGeldig.inMilliseconds || nuMs < op) return null;
    return (pad: pad, plekMs: (j['plekMs'] as num?)?.toInt() ?? 0, opMs: op);
  } catch (_) {
    return null;
  } finally {
    try {
      await f.delete();
    } catch (_) {/* weg is weg */}
  }
}

/// Speelt de muziek na deze start verder? Alleen als het nummer van het briefje vooraan staat ([vooraan]: het pad dat
/// de speler net teruggezet heeft). Een ander nummer — een radio die niet terugkomt, een rij die intussen veranderde —
/// blijft gepauzeerd, zoals na elke start.
bool speeltVerder(Hervatbriefje? b, String? vooraan) => b != null && vooraan != null && vooraan == b.pad;

/// Het batchbestandje dat wacht tot proces [pid] weg is (hoogstens ±30 s) en dan [exe] start.
///
/// Wachten is nodig: de app laat maar één kopie toe (`_claimSingleInstance`), en een nieuwe start die de oude nog
/// ziet, sluit zichzelf meteen weer af. `ping` en niet `timeout`: die weigert zonder console ("Input redirection is not
/// supported"), en dit bestandje draait losgekoppeld. Het pid staat tussen spaties, zodat 123 niet in 1234 gevonden
/// wordt. Een `%` in het pad wordt `%%`, anders leest cmd het als een variabele.
String herstartBatch({required int pid, required String exe}) => [
      '@echo off',
      'set /a n=0',
      ':wacht',
      'tasklist /FI "PID eq $pid" /NH 2>nul | find " $pid " >nul || goto start',
      'set /a n+=1',
      'if %n% geq 30 goto start',
      'ping -n 2 127.0.0.1 >nul',
      'goto wacht',
      ':start',
      'start "" "${exe.replaceAll('%', '%%')}"',
      '',
    ].join('\r\n');

/// Herstart deze app: briefje, bewaren, de nieuwe start klaarzetten, en dit proces stoppen. Geeft alleen iets terug
/// als het niet doorging (waarom), of in een toets met een nep-[stopZelf].
///
/// [speelt]: wat hier nu klinkt (pad en plek), of null. [bewaar]: alles wegschrijven zoals bij het kruisje.
///
/// [sluitAl]: is het kruisje al gegeven? Dan geen nieuwe start, maar alleen stoppen: wie afsluit, wil de app weg, en
/// het sluiten zelf hangt dan op dezelfde draad (`destroy` wacht op de motor). Het bewaren deed het kruisje al. Op
/// 04-12-2026 sloeg de bewaker twee keer alarm terwijl het afsluiten de draad 4,9 s stillegde.
Future<String> herstartZelf({
  required String map,
  required ({String pad, int plekMs})? Function() speelt,
  required Future<void> Function() bewaar,
  bool Function()? sluitAl,
  void Function(String regel)? log,
  String? exe,
  int? eigenPid,
  Future<void> Function(File bat)? startBatch,
  void Function()? stopZelf,
  int Function()? nuMs,
  Duration bewaarHoogstens = kBewaarHoogstens,
}) async {
  if (sluitAl?.call() ?? false) {
    log?.call('herstart: het kruisje is al gegeven en het beeld blijft bevroren — geen nieuwe start, alleen stoppen');
    (stopZelf ?? _stopHard)();
    return 'gestopt';
  }
  final nu = (nuMs ?? () => DateTime.now().millisecondsSinceEpoch)();
  final laatst = File(_in(map, kLaatsteHerstartNaam));
  try {
    final vorige = int.tryParse((await laatst.readAsString()).trim());
    if (vorige != null && nu >= vorige && nu - vorige < kHerstartRust.inMilliseconds) {
      final waarom = 'de vorige herstart was ${((nu - vorige) / 1000).round()} s geleden';
      log?.call('herstart: NIET — $waarom (hoogstens één per ${kHerstartRust.inMinutes} min)');
      return waarom;
    }
  } catch (_) {/* nog nooit herstart */}
  await laatst.writeAsString('$nu');

  final s = speelt();
  if (s != null) {
    try {
      await schrijfBriefje(map, pad: s.pad, plekMs: s.plekMs, nuMs: nu);
    } catch (_) {/* dan start hij gepauzeerd, zoals na elke start */}
  }
  log?.call('herstart: beeld voorgoed bevroren — bewaren en opnieuw starten'
      '${s == null ? '' : ' (speelde: ${s.pad} op ${(s.plekMs / 1000).toStringAsFixed(1)} s)'}');
  try {
    await bewaar().timeout(bewaarHoogstens);
  } catch (e) {
    log?.call('herstart: bewaren niet helemaal gelukt ($e) — toch door');
  }

  final bat = File(_in(map, 'herstart.bat'));
  await bat.writeAsString(herstartBatch(pid: eigenPid ?? pid, exe: exe ?? Platform.resolvedExecutable));
  await (startBatch ?? _startLos)(bat);
  log?.call('herstart: nieuwe start klaargezet, deze kopie stopt nu');
  (stopZelf ?? _stopHard)();
  return 'herstart';
}

Future<void> _startLos(File bat) => Process.start('cmd.exe', ['/c', bat.path], mode: ProcessStartMode.detached);

/// Hard, zoals de tweede start in main.dart: `TerminateProcess`. Een gewone `exit` draait de DLL's af en wacht op de
/// motor, en die wacht op de vastgelopen tekendraad.
void _stopHard() {
  try {
    Process.killPid(pid, ProcessSignal.sigkill);
  } catch (_) {/* dan de gewone weg */}
  exit(0);
}
