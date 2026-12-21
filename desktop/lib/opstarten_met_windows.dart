// DebridMusic vanzelf laten opstarten met Windows.
//
// **Waarom (Saber, 19-12-2026).** Hij zet de pc 's avonds uit, en na het aanzetten startte DebridMusic niet mee. Gsm,
// tv en speakers halen hun muziek op de pc, dus die vonden niets tot hij de app zelf opende. Zijn keuze: een
// schakelaar in Instellingen, en de app opent dan klein in de taakbalk. Op 21-12-2026 daarop: alleen het icoontje bij de
// klok, waar dat er is (windows/runner/flutter_window.cpp, `NaKleinStarten`).
//
// **Windows is de bron, niet settings.json.** Een opstart-app staat als regel onder [kRunSleutel]. Wie hem in
// Taakbeheer uitzet, laat die regel staan; Windows noteert dat apart onder [kGoedgekeurdSleutel]. Gemeten op deze pc:
// `02…` is aan (WallpaperEngine), `03…` is uitgezet (OneDrive, Steam, RoonServer). Een eigen vinkje in settings.json
// zou daarnaast iets anders kunnen beweren. Wat iemand in Taakbeheer koos, zet de app nooit terug.
//
// **De vlag.** De regel start de app met [kMetWindowsVlag]. Alleen dan opent het venster klein (main.dart
// `_kleinGestart`, en `Win32Window::Show` in windows/runner/win32_window.cpp); een gewone start verandert niet.
library;

import 'dart:io';

/// Staat in de opstartregel van Windows. windows/runner/main.cpp leest dezelfde tekst.
const kMetWindowsVlag = '--met-windows';

/// Wat Windows bij het aanmelden start, voor deze gebruiker.
const kRunSleutel = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

/// Wat je in Taakbeheer of in Instellingen → Apps → Opstarten aan- of uitzette.
const kGoedgekeurdSleutel = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';

/// De naam van de regel, in beide sleutels. Het verwijderprogramma ruimt hem op (windows_build.yml).
const kRunNaam = 'DebridMusic';

/// [tegengehouden]: de regel staat er, maar hij is in Windows zelf uitgezet.
enum OpstartStand { uit, aan, tegengehouden }

/// Leest en zet de opstartregel, via `reg.exe`.
class OpstartenMetWindows {
  OpstartenMetWindows({Future<ProcessResult> Function(List<String> args)? reg, String? exe})
      : _reg = reg ?? _regExe,
        _exe = exe ?? Platform.resolvedExecutable;

  final Future<ProcessResult> Function(List<String> args) _reg;
  final String _exe;

  static Future<ProcessResult> _regExe(List<String> args) =>
      Process.run('${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\reg.exe', args)
          .timeout(const Duration(seconds: 5));

  Future<OpstartStand> lees() async {
    if (await _waarde(kRunSleutel, 'REG_SZ') == null) return OpstartStand.uit;
    final g = await _waarde(kGoedgekeurdSleutel, 'REG_BINARY');
    // Het eerste byte: oneven is uitgezet.
    final eerste = g == null || g.length < 2 ? null : int.tryParse(g.substring(0, 2), radix: 16);
    return eerste != null && eerste.isOdd ? OpstartStand.tegengehouden : OpstartStand.aan;
  }

  /// Zet de regel of haalt hem weg, en geeft terug wat Windows daarna zegt.
  Future<OpstartStand> zet(bool aan) async {
    try {
      await _reg(aan
          ? ['add', kRunSleutel, '/v', kRunNaam, '/t', 'REG_SZ', '/d', '"$_exe" $kMetWindowsVlag', '/f']
          : ['delete', kRunSleutel, '/v', kRunNaam, '/f']);
    } catch (_) {/* [lees] zegt wat het geworden is */}
    return lees();
  }

  Future<String?> _waarde(String sleutel, String soort) async {
    try {
      final r = await _reg(['query', sleutel, '/v', kRunNaam]);
      if (r.exitCode != 0) return null;
      final w = RegExp('$soort\\s+(\\S.*)').firstMatch('${r.stdout}')?.group(1)?.trim();
      return w == null || w.isEmpty ? null : w;
    } catch (_) {
      return null;
    }
  }
}
