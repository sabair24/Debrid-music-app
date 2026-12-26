/// Lapt `FlutterMacOS` zodat het inlezen van een hoes geen geheugen meer leest dat de tekendraad net vrijgaf.
///
///     dart run tool/motorlap_mac.dart <app>/Contents/Frameworks/FlutterMacOS.framework/Versions/A/FlutterMacOS
///
/// **Waarom dit bestaat.** Sabers Mac-app (3.9.844) viel op 26-12-2026 weg, ~5 minuten na de start. Het crashrapport:
/// `io.worker.4`, `ImageDecoderImpeller::Decode`, image_decoder_impeller.cc:739. Dat is Flutter-fout 198113:
/// - **Tekendraad:** `ContextMTL::UpdateOffscreenLayerPixelFormat` vervangt het `Capabilities`-object van de motor, en
///   geeft het oude vrij. Op de Mac gebeurt dat bij elk beeld (`avoid_backing_store_cache`).
/// - **Werkdraad:** `ImageDecoderImpeller` vraagt datzelfde object iets, zonder het vast te houden. Komt de vrijgave er
///   net tussen, dan springt hij naar onzin.
///
/// Flutter heeft het gerepareerd in PR 198657 (master, 15-12-2026), maar 3.50.4 en 3.52.0-0.2.pre hebben dat nog niet.
///
/// **Wat de lap doet.** Buiten de tekendraad zijn er maar twee vragen aan dat object, en op Apple Silicon staat het
/// antwoord op allebei vast. De lap slaat de vraag over en neemt dat antwoord:
/// 1. `SupportsExtendedRangeFormats()` = `supportsFamily:MTLGPUFamilyApple3`. De motor vraagt dit pas als
///    `wide_gamut_enabled` aan staat, en die staat enkel aan als dezelfde vraag al "ja" gaf (`FlutterDartProject`).
/// 2. `SupportsTextureToTextureBlits()` = altijd `true` op Metal (`InferMetalCapabilities`).
///
/// Zo verandert er niets aan wat er getekend wordt. Alleen de arm64-helft wordt gelapt: er is geen Intel-Mac.
///
/// **Bij een Flutter-overstap** klopt het kenmerk (LC_UUID) niet meer en faalt de bouw met opzet. Kijk dan eerst of
/// `capabilities_by_format_` in `impeller/renderer/backend/metal/context_mtl.h` van die versie staat:
/// - **Ja:** de fout is weg. Haal de stap uit apple_build.yml, samen met dit bestand en zijn toets.
/// - **Nee:** bepaal de twee plekken opnieuw. Haal
///   `flutter_infra_release/flutter/<motor>/darwin-x64-release/framework.zip` op (de dSYM zit erin), ontleed de
///   arm64-helft en zoek de regels `GetCapabilities()->SupportsExtendedRangeFormats()` (in `Decode`) en
///   `capabilities->SupportsTextureToTextureBlits()` (in `DecompressTexture`). Kijk ook na of er buiten de tekendraad
///   geen lezer bij kwam: `git grep "GetCapabilities()" -- engine/src/flutter/lib/ui`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'motorlap.dart' show Uitslag;

/// Eén plek: het adres in de arm64-helft, de instructies die er horen te staan, en waarmee ze beginnen na de lap.
typedef MacPlek = ({int positie, List<int> voor, List<int> na});

/// Eén bekende motor.
class MacLap {
  const MacLap({required this.motor, required this.plekken});

  /// Flutter-versie en motor-hash, alleen voor de melding.
  final String motor;
  final List<MacPlek> plekken;
}

/// Het kenmerk (LC_UUID) van de arm64-helft, met de lap die erbij hoort. Geen sha256 zoals bij Windows: Xcode zet er
/// bij het bouwen een andere handtekening in, en dan is het bestand anders terwijl de code gelijk is.
const bekendeMacMotoren = <String, MacLap>{
  '4C4C448B-5555-3144-A1CC-E842B9163F6E': MacLap(
    motor: 'Flutter 3.50.0, motor 371f77202a73e8dff57a8b3bff75bca55c090aee',
    plekken: [
      // Decode: wide_gamut_enabled && context->GetCapabilities()->SupportsExtendedRangeFormats()
      (
        positie: 0x94C350,
        voor: [
          0xF9400A60, // ldr x0, [x19, #0x10]   context
          0xF9400008, // ldr x8, [x0]
          0xF9401508, // ldr x8, [x8, #0x28]    GetCapabilities
          0xD63F0100, // blr x8
          0xF9400000, // ldr x0, [x0]           het object, zonder het vast te houden
          0xF9400008, // ldr x8, [x0]
          0xF9405908, // ldr x8, [x8, #0xb0]    SupportsExtendedRangeFormats — hier viel hij
          0xD63F0100, // blr x8
          0xAA0003F7, // mov x23, x0
          0x14000026, // b 0x94c40c
        ],
        na: [
          0x52800037, // mov w23, #1
          0x1400002E, // b 0x94c40c
        ],
      ),
      // DecompressTexture: … || !capabilities->SupportsTextureToTextureBlits()
      (
        positie: 0x9464F8,
        voor: [
          0xF9400100, // ldr x0, [x8]           het object
          0xF9400008, // ldr x8, [x0]
          0xF9401508, // ldr x8, [x8, #0x28]    SupportsTextureToTextureBlits
          0xD63F0100, // blr x8
          0x36000380, // tbz w0, #0, 0x946578   nee: verkleinen op de processor
        ],
        na: [
          0x14000005, // b 0x94650c
        ],
      ),
    ],
  ),
};

/// Het kenmerk van de motor staat niet in [bekendeMacMotoren].
class MacMotorOnbekend implements Exception {
  MacMotorOnbekend(this.uuid);
  final String uuid;
  @override
  String toString() => 'FlutterMacOS is een motor die de lap niet kent (LC_UUID $uuid).\n'
      'Zonder lap komt de crash bij het inlezen van hoezen terug (zie tool/motorlap_mac.dart: "Bij een '
      'Flutter-overstap").';
}

const _arm64 = 0x0100000C;

/// Waar de arm64-helft begint: in een universeel bestand volgens de lijst vooraan, anders op 0.
int _arm64Begin(ByteData d) {
  if (d.getUint32(0) != 0xCAFEBABE) return 0;
  for (var i = 0, n = d.getUint32(4); i < n; i++) {
    if (d.getUint32(8 + i * 20) == _arm64) return d.getUint32(8 + i * 20 + 8);
  }
  throw StateError('geen arm64-helft in dit bestand');
}

/// Het LC_UUID van de Mach-O op [begin].
String _uuid(ByteData d, int begin) {
  int w(int plek) => d.getUint32(begin + plek, Endian.little);
  if (w(0) != 0xFEEDFACF || w(4) != _arm64) throw StateError('geen arm64-Mach-O op $begin');
  var plek = 32;
  for (var i = 0, n = w(16); i < n; i++) {
    if (w(plek) == 0x1B) {
      final hex = [for (var j = 0; j < 16; j++) d.getUint8(begin + plek + 8 + j).toRadixString(16).padLeft(2, '0')]
          .join()
          .toUpperCase();
      return [(0, 8), (8, 12), (12, 16), (16, 20), (20, 32)].map((s) => hex.substring(s.$1, s.$2)).join('-');
    }
    plek += w(plek + 4);
  }
  throw StateError('geen LC_UUID in dit bestand');
}

/// Lapt [bytes] ter plekke. Gooit [MacMotorOnbekend] bij een onbekende motor, en een [StateError] als er op een plek
/// iets anders staat dan verwacht; dan is er nog niets veranderd.
Uitslag lapMacMotor(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  final begin = _arm64Begin(d);
  final uuid = _uuid(d, begin);
  final lap = bekendeMacMotoren[uuid];
  if (lap == null) throw MacMotorOnbekend(uuid);
  bool staat(MacPlek p, List<int> wat) => [
        for (final (i, w) in wat.indexed) d.getUint32(begin + p.positie + i * 4, Endian.little) == w,
      ].every((ja) => ja);
  if (lap.plekken.every((p) => staat(p, [...p.na, ...p.voor.skip(p.na.length)]))) return Uitslag.alGelapt;
  for (final p in lap.plekken) {
    if (!staat(p, p.voor)) throw StateError('op 0x${p.positie.toRadixString(16)} staat iets anders dan verwacht');
  }
  for (final p in lap.plekken) {
    for (final (i, w) in p.na.indexed) {
      d.setUint32(begin + p.positie + i * 4, w, Endian.little);
    }
  }
  return Uitslag.gelapt;
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('gebruik: dart run tool/motorlap_mac.dart <pad naar FlutterMacOS>');
    exitCode = 2;
    return;
  }
  final bestand = File(args.single);
  final bytes = bestand.readAsBytesSync();
  try {
    final uitslag = lapMacMotor(bytes);
    if (uitslag == Uitslag.gelapt) bestand.writeAsBytesSync(bytes, flush: true);
    stdout.writeln(uitslag == Uitslag.gelapt
        ? 'OK: FlutterMacOS gelapt (hoezen inlezen leest het object van de tekendraad niet meer)'
        : 'OK: FlutterMacOS was al gelapt');
  } on MacMotorOnbekend catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  } on StateError catch (e) {
    stderr.writeln('lap mislukt: ${e.message}');
    exitCode = 1;
  }
}
