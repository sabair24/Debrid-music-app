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
// (`afsluiten`), start de app opnieuw met [kNaHerstartVlag] ([startLos]), en stopt dit proces hard
// (`TerminateProcess`, zoals de tweede start in main.dart: een gewone `exit` wacht op de motor, en die wacht op de
// vastgelopen draad). De nieuwe kopie wacht tot de oude het slot loslaat ([neemSlot]), leest het briefje
// ([leesBriefje]) en drukt op afspelen als hetzelfde nummer vooraan staat.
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

/// De vlag waarmee de app zichzelf na een herstart opnieuw start: de nieuwe kopie wacht dan op het slot ([neemSlot]).
const kNaHerstartVlag = '--na-herstart';

/// Zo lang wacht een start met [kNaHerstartVlag] hoogstens tot de vorige kopie het slot loslaat.
const kSlotWachtHoogstens = Duration(seconds: 30);

/// Neemt het slot van de enige kopie: een poort op 127.0.0.1 die de app vasthoudt zolang hij draait (main.dart,
/// `_claimSingleInstance`). Null als een ander proces hem heeft.
///
/// Na een herstart ([naHerstart]) is die ander de vorige kopie, die nog aan het stoppen is: dan opnieuw proberen, om de
/// [tussen], tot [wachtHoogstens], in plaats van meteen op te geven. Een gewone tweede start wacht niet: die haalt het
/// venster van de draaiende kopie naar voren.
///
/// **Waarom zo (05-12-2026, de proef op de pc).** Eerst wachtte een batchbestandje met `tasklist | find` tot het oude
/// proces weg was. Losgekoppeld gestart heeft cmd geen console; elk hulpprogramma krijgt dan een eigen, nieuwe
/// console, en de omleiding valt weg: `tasklist` schreef 0 bytes (gemeten), `find` las van zijn eigen console en
/// wachtte eeuwig, en de app kwam niet terug. PowerShell start losgekoppeld helemaal niet (ook gemeten). Nu wacht de
/// nieuwe kopie zelf, en op het enige wat telt: het slot.
///
/// Gewacht wordt alleen als de poort in gebruik is ([slotBezet]); een poort die Windows uitsluit wordt niet vrij door
/// te wachten. Niet aankloppen om te zien wie er luistert: de draaiende kopie haalt bij elke aanklop haar venster naar
/// voren. [binden]: alleen voor de toets.
Future<ServerSocket?> neemSlot(
  int poort, {
  bool naHerstart = false,
  Duration wachtHoogstens = kSlotWachtHoogstens,
  Duration tussen = const Duration(milliseconds: 200),
  void Function(String regel)? log,
  Future<ServerSocket> Function(int poort)? binden,
}) async {
  final klok = Stopwatch()..start();
  var pogingen = 0;
  while (true) {
    pogingen++;
    try {
      final s = await (binden ?? _bindLoopback)(poort);
      if (naHerstart) log?.call('na herstart: het slot na ${klok.elapsedMilliseconds} ms ($pogingen× geprobeerd)');
      return s;
    } on SocketException catch (e) {
      if (!naHerstart) return null;
      if (!slotBezet(e)) {
        log?.call('na herstart: het slot is niet te nemen (${e.osError?.errorCode}: ${e.osError?.message ?? e.message}) '
            '— niet gewacht');
        return null;
      }
      if (klok.elapsed >= wachtHoogstens) {
        log?.call('na herstart: de vorige kopie houdt het slot nog na ${klok.elapsed.inSeconds} s — opgegeven');
        return null;
      }
      await Future<void>.delayed(tussen);
    }
  }
}

Future<ServerSocket> _bindLoopback(int poort) => ServerSocket.bind(InternetAddress.loopbackIPv4, poort);

/// Houdt iemand de poort vast? Gemeten op Windows (05-12-2026): een ander proces geeft 10048 ("in gebruik"), een
/// uitgesloten poort 10013 (toegang). 98 en 48: "in gebruik" op Linux en macOS. -1: Dart zelf weigert een tweede bind
/// in hetzelfde proces (zo bootst een toets de vorige kopie na). Alleen hierop heeft wachten zin.
bool slotBezet(SocketException e) => const {10048, 98, 48, -1}.contains(e.osError?.errorCode);

/// Houdt een draaiende kopie het slot vast? Zonder aan te kloppen, want daarop haalt die haar venster naar voren. Voor
/// een start door Windows zelf (opstarten_met_windows.dart): die hoort niets te laten opspringen.
Future<bool> slotIsBezet(int poort, {Future<ServerSocket> Function(int poort)? binden}) async {
  try {
    await (await (binden ?? _bindLoopback)(poort)).close();
    return false;
  } on SocketException catch (e) {
    return slotBezet(e);
  }
}

/// Start [exe] met [args], los van dit proces: het moet blijven leven als dit proces daarna hard stopt. Het erft het
/// slot niet (gemeten: na het sluiten van de poort in de ouder bindt die opnieuw, terwijl het kind nog leeft).
Future<Process> startLos(String exe, List<String> args) => Process.start(exe, args, mode: ProcessStartMode.detached);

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
  Future<void> Function(String exe, List<String> args)? start,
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

  try {
    await (start ?? startLos)(exe ?? Platform.resolvedExecutable, const [kNaHerstartVlag]);
  } catch (e) {
    // Dan blijft deze kopie (bevroren, maar de muziek loopt), en telt de rust niet: de bewaker mag het over een
    // minuut nog eens vragen in plaats van een uur te zwijgen.
    log?.call('herstart: de nieuwe kopie starten lukte niet ($e) — deze kopie blijft');
    rethrow;
  }
  // Pas na een geslaagde start: de rust telt voor een herstart die echt gebeurde. De bewaker vraagt hoogstens elke
  // minuut (warmtemeter.dart), dus tijdens het bewaren komt er geen tweede.
  try {
    await laatst.writeAsString('$nu');
  } catch (_) {/* dan geen rust: liever nog eens herstarten dan bevroren blijven */}
  log?.call('herstart: nieuwe kopie gestart ($kNaHerstartVlag, die wacht op het slot), deze kopie stopt nu');
  (stopZelf ?? _stopHard)();
  return 'herstart';
}

/// Hard, zoals de tweede start in main.dart: `TerminateProcess`. Een gewone `exit` draait de DLL's af en wacht op de
/// motor, en die wacht op de vastgelopen tekendraad.
void _stopHard() {
  try {
    Process.killPid(pid, ProcessSignal.sigkill);
  } catch (_) {/* dan de gewone weg */}
  exit(0);
}
