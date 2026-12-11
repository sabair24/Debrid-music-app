/// Lapt `flutter_windows.dll` zodat alleen de tekendraad van de motor de grafische kaart aanspreekt.
///
///     dart run tool/motorlap.dart build\windows\x64\runner\Release\flutter_windows.dll
///
/// **Waarom dit bestaat.** Saber, 11-12-2026: *"Had deze morgen de app gestart, maar toen sluiten hij
/// vanzelf"*. Er waren negen crashes sinds 20-11, telkens in het NVIDIA-stuurprogramma (`nvwgf2umx.dll`,
/// c0000005). Vier minidumps zijn gelezen met de symbolen van deze motor, en alle vier tonen hetzelfde
/// beeld:
/// - **IO-draad:** `ImageDecoderSkia::Decode → UploadRasterImage → SkImages::CrossContextTextureFromPixmap
///   → GrGLGpu::prepareTextureForCrossContextUsage → GL_Flush → rx::Renderer11::flush`. Een gedecodeerde
///   hoes gaat via de tweede GL-context (de "resource context") naar de kaart.
/// - **Tekendraad:** wacht in `GL_WaitSync` op de globale mutex van ANGLE.
/// - **Werkdraad van het stuurprogramma:** leest `[rdx+18h]` met rdx = 0 en neemt het hele proces mee.
///
/// Het gebeurde telkens als er veel hoezen tegelijk binnenkwamen: na "scan/hoezen (1401) klaar", of na een
/// releasesronde van 131 albums. Andere bronnen (RivaTuner, het scherm) zijn uitgesloten, zie het geheugen
/// "pc-crash-nvidia-werkdraad-11-12". De tekendraad zelf flusht elk beeld, duizenden keren per minuut,
/// zonder ooit te vallen. Wat het stuurprogramma niet aankan, is een TWEEDE draad die hetzelfde D3D11-apparaat
/// flusht.
///
/// **Wat de lap doet.** De embedder geeft de motor een `make_resource_current`-terugroep
/// (`GetOpenGLRendererConfig::<lambda_32>`, opgeslagen op `FlutterRendererConfig+0x30`). Die laat nu meteen
/// `false` terugkomen (`xor eax,eax; ret`). De motor heeft daarvoor zelf een uitweg:
/// - `EmbedderSurfaceGL::CreateResourceContext` meldt "Could not create a resource context for async
///   texture uploads" en gaat zonder door.
/// - `CrossContextTextureFromPixmap(nullptr, …)` maakt dan `RasterFromPixmapCopy`. De hoes blijft in het
///   geheugen, en Skia zet hem pas op de tekendraad op de kaart, de eerste keer dat hij getekend wordt.
///
/// Zo spreekt er nog maar één draad de kaart aan.
///
/// **Bij een Flutter-overstap** klopt de vingerafdruk niet meer en faalt de bouw met opzet. Laat de lap niet
/// stil wegvallen, want dan komt de crash terug. Opnieuw bepalen gaat zo:
/// 1. Haal de motor-hash op: `bin/internal/engine.version` van de framework-commit.
/// 2. Download `flutter_infra_release/flutter/<motor>/windows-x64-release/windows-x64-flutter.zip`; daar zit
///    de pdb in.
/// 3. Zoek in `FlutterWindowsEngine::Run` welke `GetOpenGLRendererConfig`-lambda naar `[rdx+30h]`
///    geschreven wordt. Die roept vtabel-slot +20h van `egl::Manager` aan (`resource_context`), en daarna
///    `Context::MakeCurrent`.
/// 4. Bestandspositie = RVA − 0x1000 + 0x400, tenzij `.text` anders ligt (zie `!dh -s`).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Eén bekende motor: waar de terugroep staat, wat er hoort te staan en wat er komt te staan.
class Lap {
  const Lap({
    required this.motor,
    required this.positie,
    required this.voor,
    required this.na,
    required this.naSha,
  });

  /// Flutter-versie en motor-hash, alleen voor de melding.
  final String motor;

  /// Bestandspositie van de eerste byte van de terugroep.
  final int positie;

  /// Wat er moet staan voordat er gelapt wordt. Lang genoeg om de render-terugroep (slot +18h) en de
  /// resource-terugroep (slot +20h) uit elkaar te houden: die verschillen alleen in `48 8B 40 18/20`.
  final List<int> voor;

  /// Wat er komt te staan: `xor eax,eax; ret`.
  final List<int> na;

  /// SHA-256 van het gelapte bestand. Zo is een tweede lapronde een no-op.
  final String naSha;
}

/// SHA-256 van het ongelapte bestand, met de lap die erbij hoort.
const bekendeMotoren = <String, Lap>{
  'a82241d4c548ac20229eb8a46e7442c22e6b94f1f1415369c3813e903a345d1e': Lap(
    motor: 'Flutter 3.50.0, motor 371f77202a73e8dff57a8b3bff75bca55c090aee',
    positie: 0x199B6, // RVA 0x1A5B6, GetOpenGLRendererConfig::<lambda_32>::__invoke
    voor: [
      0x48, 0x83, 0xEC, 0x28, //             sub rsp,28h
      0x48, 0x8B, 0x89, 0x00, 0x02, 0x00, 0x00, // mov rcx,[rcx+200h]   (host->egl_manager_)
      0x48, 0x85, 0xC9, //                   test rcx,rcx
      0x74, 0x25, //                         je …
      0x48, 0x8B, 0x01, //                   mov rax,[rcx]
      0x48, 0x8B, 0x40, 0x20, //             mov rax,[rax+20h]    (resource_context)
    ],
    na: [0x31, 0xC0, 0xC3],
    naSha: '58a23942cc3a748940e8a7a0999b343cf1460d908120865b17da278e38c7637b',
  ),
};

/// De motor in het bestand staat niet in [bekendeMotoren].
class MotorOnbekend implements Exception {
  MotorOnbekend(this.sha);
  final String sha;
  @override
  String toString() =>
      'flutter_windows.dll is een motor die de lap niet kent (sha256 $sha).\n'
      'Zonder lap komt de NVIDIA-crash terug (zie tool/motorlap.dart: "Bij een Flutter-overstap").';
}

/// Uitslag van [lapMotor].
enum Uitslag { gelapt, alGelapt }

/// Lapt [bytes] ter plekke. Gooit [MotorOnbekend] bij een onbekende motor, en een [StateError] als de
/// bytes op de plek niet kloppen.
Uitslag lapMotor(Uint8List bytes, {Map<String, Lap> motoren = bekendeMotoren}) {
  final sha = sha256.convert(bytes).toString();
  if (motoren.values.any((l) => l.naSha == sha)) return Uitslag.alGelapt;
  final lap = motoren[sha];
  if (lap == null) throw MotorOnbekend(sha);
  for (var i = 0; i < lap.voor.length; i++) {
    if (bytes[lap.positie + i] != lap.voor[i]) {
      throw StateError('byte ${lap.positie + i} is ${bytes[lap.positie + i]}, verwacht ${lap.voor[i]}');
    }
  }
  bytes.setRange(lap.positie, lap.positie + lap.na.length, lap.na);
  final nieuw = sha256.convert(bytes).toString();
  if (nieuw != lap.naSha) throw StateError('na het lappen sha256 $nieuw, verwacht ${lap.naSha}');
  return Uitslag.gelapt;
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('gebruik: dart run tool/motorlap.dart <pad naar flutter_windows.dll>');
    exitCode = 2;
    return;
  }
  final bestand = File(args.single);
  final bytes = bestand.readAsBytesSync();
  try {
    final uitslag = lapMotor(bytes);
    if (uitslag == Uitslag.gelapt) bestand.writeAsBytesSync(bytes, flush: true);
    stdout.writeln(uitslag == Uitslag.gelapt
        ? 'OK: flutter_windows.dll gelapt (geen tweede draad meer naar de kaart)'
        : 'OK: flutter_windows.dll was al gelapt');
  } on MotorOnbekend catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  } on StateError catch (e) {
    stderr.writeln('lap mislukt: ${e.message}');
    exitCode = 1;
  }
}
