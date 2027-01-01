/// Leest een digitaal boekje: een pdf, met letters die op elke maat scherp zijn.
///
/// Windows kan dat zelf ([Windows.Data.Pdf]), dus er komt geen programma bij. Het draait in een eigen proces: gaat er iets mis met
/// een pdf van het internet, dan speelt je muziek door.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../prullenbak.dart' show psGecodeerd;

/// Maakt van elke bladzijde van [pdf] een plaatje in [naar], [hoog] punten hoog. Op volgorde; null als hij niet te lezen is.
typedef PdfLezer = Future<List<File>?> Function(Uint8List pdf, Directory naar, int hoog);

/// Meer bladzijden heeft geen boekje.
const _hoogstens = 80;

/// "Take Care", acht bladzijden van 2200 punten: anderhalve seconde.
const _geduld = Duration(minutes: 2);

/// De lezer van dit toestel, of null als het er geen heeft.
PdfLezer? get pdfLezer => Platform.isWindows ? leesPdf : null;

Future<List<File>?> leesPdf(Uint8List pdf, Directory naar, int hoog) async {
  final s = Platform.pathSeparator, bron = File('${naar.path}${s}boekje.pdf');
  try {
    await bron.writeAsBytes(pdf);
    final p = await Process.start('powershell.exe', [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', //
      psGecodeerd(_script(bron.absolute.path, naar.absolute.path, hoog)),
    ]);
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
    final code = await p.exitCode.timeout(_geduld, onTimeout: () {
      p.kill();
      return -1;
    });
    if (code != 0) return null;
    final l = [for (final f in await naar.list().toList()) if (f is File && f.path.endsWith('.png')) f]
      ..sort((a, b) => a.path.compareTo(b.path));
    return l.isEmpty ? null : l;
  } on IOException {
    return null;
  } finally {
    try {
      if (await bron.exists()) await bron.delete();
    } on FileSystemException {
      // De map eromheen wordt ook opgeruimd.
    }
  }
}

String _script(String pdf, String naar, int hoog) {
  String tekst(String x) => "'${x.replaceAll("'", "''")}'";
  return '''
\$ErrorActionPreference = 'Stop'
try {
  (Get-Process -Id \$PID).PriorityClass = 'BelowNormal'
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
  [void][Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
  [void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
  \$taken = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { \$_.Name -eq 'AsTask' -and \$_.GetParameters().Count -eq 1 }
  \$metUitkomst = @(\$taken | Where-Object { \$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
  \$zonder = @(\$taken | Where-Object { \$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]
  function Wait-Uitkomst(\$werk, \$soort) {
    \$t = \$metUitkomst.MakeGenericMethod(\$soort).Invoke(\$null, @(\$werk))
    \$t.Wait()
    \$t.Result
  }
  \$bestand = Wait-Uitkomst ([Windows.Storage.StorageFile]::GetFileFromPathAsync(${tekst(pdf)})) ([Windows.Storage.StorageFile])
  \$boek = Wait-Uitkomst ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync(\$bestand)) ([Windows.Data.Pdf.PdfDocument])
  if (\$boek.PageCount -gt $_hoogstens) { exit 3 }
  for (\$i = 0; \$i -lt \$boek.PageCount; \$i++) {
    \$blad = \$boek.GetPage(\$i)
    \$hoe = New-Object Windows.Data.Pdf.PdfPageRenderOptions
    \$hoe.DestinationHeight = $hoog
    \$hoe.DestinationWidth = [math]::Max(1, [math]::Min(4 * $hoog, [math]::Round($hoog * \$blad.Size.Width / \$blad.Size.Height)))
    \$stroom = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
    \$zonder.Invoke(\$null, @(\$blad.RenderToStreamAsync(\$stroom, \$hoe))).Wait()
    \$lees = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead(\$stroom.GetInputStreamAt(0))
    \$uit = [System.IO.File]::Create([System.IO.Path]::Combine(${tekst(naar)}, ('{0:000}.png' -f \$i)))
    \$lees.CopyTo(\$uit)
    \$uit.Close()
    \$stroom.Dispose()
    \$blad.Dispose()
  }
  exit 0
} catch { exit 1 }
''';
}
