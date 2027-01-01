/// Maakt van een kleine scan een bladzijde die twee keer zo groot en scherp is, zonder er iets aan te veranderen.
///
/// Discogs bewaart een scan op 600 punten, en daar is een boekje niet op te lezen. Gemeten op 01-01-2027 op 40 echte
/// bladzijden van 1200 punten, verkleind tot wat Discogs ervan zou maken en dan hersteld: van de woorden die op de grote scan
/// te lezen zijn, bleef er 35 % over, met gewoon verscherpen 51 %, en hiermee 63 %. Van een stuk of dertig andere modellen won er
/// geen; wie mooiere beelden geeft, verzint er letters bij.
///
/// Het model mag alleen scherpte toevoegen. Zijn beeld gaat terug naar de maat van de scan, en wat daar afwijkt van de scan
/// wordt ervan afgetrokken. Wijkt het te veel af, dan blijft de scan.
library;

import 'dart:async';
import 'dart:io';

import '../beeldmaat.dart' show imageSize;

/// Lager dan dit is een bladzijde klein.
const kKleineBladzijde = 900;

/// Hoger wordt een bladzijde nergens bewaard.
const kHoogsteBlad = 1400;

const kMotorNaam = 'realesrgan-ncnn-vulkan.exe';
const kMotorModel = 'realesrnet-x4plus';

/// Hoe goed het beeld van de motor, teruggebracht tot de maat van de scan, op die scan moet lijken. In dB.
///
/// Gemeten: goede beelden 23,8 en hoger, hetzelfde beeld acht punten verschoven hoogstens 18,6, een andere bladzijde 9,4.
const _zelfdeBlad = 21.0;

/// Maakt van elk beeld in de ene map een viermaal zo groot `.png` in de andere. False als hij hier niet draait.
typedef Motor = Future<bool> Function(Directory van, Directory naar);

/// Welke bladzijden gelukt zijn; van een andere staat er niets. Null als de motor hier niet draait.
typedef Verscherper = Future<List<bool>?> Function(List<({File van, File naar})> bladen);

/// De motor naast de app in [appMap], of null. Hij komt mee met de Windows-app.
String? motorPad(Directory appMap) {
  final s = Platform.pathSeparator, map = '${appMap.path}${s}verscherpen';
  final nodig = [kMotorNaam, 'models$s$kMotorModel.bin', 'models$s$kMotorModel.param'];
  return nodig.every((x) => File('$map$s$x').existsSync()) ? '$map$s$kMotorNaam' : null;
}

/// Op de videokaart, in een eigen proces. In stukjes van 128 punten: dan komt de app er steeds tussen, en blijft bladeren op
/// dezelfde snelheid (gemeten: 146 beelden per seconde, met en zonder).
Motor motorVan(String exe) => (van, naar) async {
      final p = await Process.start(exe, [
        '-i', van.path, '-o', naar.path, '-n', kMotorModel, '-s', '4', '-t', '128', '-j', '1:1:1', '-f', 'png', //
      ], workingDirectory: File(exe).parent.path);
      unawaited(p.stdout.drain<void>());
      unawaited(p.stderr.drain<void>());
      final code = await p.exitCode.timeout(const Duration(minutes: 3), onTimeout: () {
        p.kill();
        return -1;
      });
      return code == 0;
    };

Verscherper verscherpMet({required String ffmpeg, required Motor motor}) => (bladen) async {
      final werk = await Directory.systemTemp.createTemp('boekje_scherp');
      final s = Platform.pathSeparator;
      try {
        final van = await Directory('${werk.path}${s}van').create(), naar = await Directory('${werk.path}${s}naar').create();
        final maten = <({int w, int h})?>[];
        for (final (i, b) in bladen.indexed) {
          final bytes = await b.van.readAsBytes(), m = imageSize(bytes);
          maten.add(m);
          if (m != null) await File('${van.path}$s$i.jpg').writeAsBytes(bytes);
        }
        if (maten.every((m) => m == null)) return List.filled(bladen.length, false);
        if (!await motor(van, naar) || await naar.list().isEmpty) return null;
        return [
          for (final (i, b) in bladen.indexed)
            maten[i] != null && await _bijHetOrigineel(ffmpeg, '${van.path}$s$i.jpg', '${naar.path}$s$i.png', maten[i]!, b.naar),
        ];
      } on Exception {
        return null;
      } finally {
        try {
          await werk.delete(recursive: true);
        } on FileSystemException {
          // Windows houdt hem soms nog even vast; het is een tijdelijke map.
        }
      }
    };

Future<bool> _bijHetOrigineel(String ffmpeg, String scan, String groot, ({int w, int h}) m, File naar) async {
  if (!await File(groot).exists()) return false;
  final h = (m.h * 2 > kHoogsteBlad ? kHoogsteBlad : m.h * 2) & ~1, w = (m.w * h / m.h / 2).round() * 2;
  final klein = '${m.w}:${m.h}', nieuw = '$w:$h', deel = File('${naar.path}.deel');
  try {
    final r = await Process.run(ffmpeg, [
      '-v', 'info', '-hide_banner', '-nostats', '-y', '-i', scan, '-i', groot, '-filter_complex', //
      // De korrel van een JPEG hoort niet bij het boekje; zonder dit zet de correctie hem terug.
      '[0:v]format=gbrp,nlmeans=s=1.6:p=5:r=7,split[o1][o2];'
          '[1:v]format=gbrp,scale=$nieuw:flags=area,split[g1][g2];'
          '[g1]scale=$klein:flags=area,split[k1][k2];'
          '[o1][k1]blend=all_mode=grainextract,scale=$nieuw:flags=lanczos[r];'
          '[g2][r]blend=all_mode=grainmerge[u];'
          '[k2][o2]psnr[n]',
      '-map', '[u]', '-frames:v', '1', '-q:v', '3', '-pix_fmt', 'yuvj420p', '-c:v', 'mjpeg', '-f', 'image2', '-update', '1', //
      deel.path, '-map', '[n]', '-f', 'null', '-',
    ]);
    final lijkt = RegExp(r'PSNR.*average:(inf|[\d.]+)').firstMatch('${r.stderr}')?.group(1);
    final db = lijkt == 'inf' ? double.infinity : double.tryParse(lijkt ?? '') ?? 0;
    if (r.exitCode != 0 || db < _zelfdeBlad || imageSize(await deel.readAsBytes()) == null) return false;
    await deel.rename(naar.path);
    return true;
  } on Exception {
    return false;
  } finally {
    try {
      if (await deel.exists()) await deel.delete();
    } on FileSystemException {
      // De volgende poging schrijft eroverheen.
    }
  }
}
